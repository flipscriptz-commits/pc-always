#[cfg(test)]
#[path = "directory/tests/security.rs"]
mod security_tests;

use super::super::{
    installer_shell::{get_known_folder, get_system_executable, path_for_cmd_environment},
    wide_string,
};
use hbb_common::{anyhow::anyhow, bail, log, ResultType};
use std::{
    fs, mem,
    os::windows::fs::MetadataExt,
    path::{Path, PathBuf},
};
use windows::{
    core::{w, PCWSTR},
    Win32::{
        Foundation::{LocalFree, HLOCAL},
        Security::{
            Authorization::{
                ConvertStringSecurityDescriptorToSecurityDescriptorW, SDDL_REVISION_1,
            },
            PSECURITY_DESCRIPTOR, SECURITY_ATTRIBUTES,
        },
        Storage::FileSystem::{CreateDirectoryW, FILE_ATTRIBUTE_REPARSE_POINT},
        UI::Shell::FOLDERID_ProgramData,
    },
};

pub(in crate::platform::windows) fn path() -> ResultType<PathBuf> {
    let system = get_system_executable("")?;
    let windows = system
        .parent()
        .ok_or_else(|| anyhow!("System directory has no parent"))?;
    let temporary = windows.join("Temp");
    let parent = temporary_parent(&temporary)?;
    Ok(parent.join(format!(
        "rustdesk-install-{}",
        uuid::Uuid::new_v4().simple()
    )))
}

fn temporary_parent(temporary: &Path) -> ResultType<PathBuf> {
    let parent = if has_reparse_parent(temporary)? {
        let fallback = get_known_folder(&FOLDERID_ProgramData)?;
        if has_reparse_parent(&fallback)? {
            bail!(
                "Installer fallback directory contains a reparse point: {}",
                fallback.display()
            );
        }
        log::warn!(
            "Installer temporary directory contains a reparse point; using {} instead of {}",
            fallback.display(),
            temporary.display()
        );
        fallback
    } else {
        temporary.to_owned()
    };
    if !supports_acls(&parent).map_err(|error| {
        anyhow!(
            "Failed to inspect installer volume {}: {error}",
            parent.display()
        )
    })? {
        bail!(
            "Installer temporary volume does not support persistent ACLs: {}",
            parent.display()
        );
    }
    Ok(parent)
}

fn has_reparse_parent(path: &Path) -> ResultType<bool> {
    for parent in path.ancestors() {
        let metadata = fs::symlink_metadata(parent).map_err(|err| {
            anyhow!(
                "Failed to inspect installer temporary parent {}: {err}",
                parent.display()
            )
        })?;
        if metadata.file_attributes() & FILE_ATTRIBUTE_REPARSE_POINT.0 != 0 {
            return Ok(true);
        }
        if !metadata.is_dir() {
            bail!(
                "Installer temporary parent is not a regular directory: {}",
                parent.display()
            );
        }
    }
    Ok(false)
}

fn supports_acls(path: &Path) -> ResultType<bool> {
    use std::os::windows::{fs::OpenOptionsExt, io::AsRawHandle};
    use windows::Win32::{
        Foundation::HANDLE,
        Storage::FileSystem::{
            GetVolumeInformationByHandleW, FILE_FLAG_BACKUP_SEMANTICS, FILE_READ_ATTRIBUTES,
            FILE_SHARE_DELETE, FILE_SHARE_READ, FILE_SHARE_WRITE,
        },
    };

    let directory = fs::OpenOptions::new()
        .access_mode(FILE_READ_ATTRIBUTES.0)
        .share_mode((FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE).0)
        .custom_flags(FILE_FLAG_BACKUP_SEMANTICS.0)
        .open(path)?;
    let mut flags = 0;
    unsafe {
        GetVolumeInformationByHandleW(
            HANDLE(directory.as_raw_handle()),
            None,
            None,
            None,
            Some(&mut flags),
            None,
        )?;
    }
    Ok(flags & winapi::um::winnt::FILE_PERSISTENT_ACLS != 0)
}

pub(super) fn create(path: &Path) -> ResultType<()> {
    let wide_path = wide_string(path_for_cmd_environment(path)?);
    let mut descriptor = PSECURITY_DESCRIPTOR::default();
    // OWNER RIGHTS removes the ordinary creator's implicit WRITE_DAC permission.
    // The owner can inspect the ACL, but only Administrators/SYSTEM can modify contents.
    // https://learn.microsoft.com/windows-server/identity/ad-ds/manage/understand-special-identities-groups#owner-rights
    unsafe {
        ConvertStringSecurityDescriptorToSecurityDescriptorW(
            w!("D:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)(A;OICI;RC;;;OW)"),
            SDDL_REVISION_1,
            &mut descriptor,
            None,
        )?;
    }
    let attributes = SECURITY_ATTRIBUTES {
        nLength: mem::size_of::<SECURITY_ATTRIBUTES>() as u32,
        lpSecurityDescriptor: descriptor.0,
        bInheritHandle: false.into(),
    };
    let result = unsafe { CreateDirectoryW(PCWSTR(wide_path.as_ptr()), Some(&attributes)) };
    unsafe { LocalFree(Some(HLOCAL(descriptor.0))) };
    result.map_err(|err| {
        anyhow!(
            "Failed to create protected installer directory {}: {err}",
            path.display()
        )
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use winapi::um::winnt::MAXIMUM_ALLOWED;
    use windows::{
        core::{Owned, BOOL},
        Win32::{
            Foundation::HANDLE,
            Security::{
                AccessCheck,
                Authorization::{GetNamedSecurityInfoW, SE_FILE_OBJECT},
                DuplicateToken, SecurityImpersonation, DACL_SECURITY_INFORMATION, GENERIC_MAPPING,
                GROUP_SECURITY_INFORMATION, OWNER_SECURITY_INFORMATION, PRIVILEGE_SET,
                TOKEN_DUPLICATE, TOKEN_QUERY,
            },
            Storage::FileSystem::{
                FILE_ALL_ACCESS, FILE_GENERIC_EXECUTE, FILE_GENERIC_READ, FILE_GENERIC_WRITE,
                READ_CONTROL,
            },
            System::Threading::{GetCurrentProcess, OpenProcessToken},
        },
    };

    #[test]
    fn protected_directory_enforces_creator_permissions() {
        let elevated =
            super::super::super::is_elevated(None).expect("creator elevation should be available");
        // The user-owned parent allows cleanup through DELETE_CHILD. AccessCheck
        // below checks the child's DACL, not that separate parent permission.
        let directory = std::env::temp_dir().join(format!(
            "rustdesk_installer_acl_{}",
            uuid::Uuid::new_v4().simple()
        ));
        create(&directory).expect("production directory creation should succeed");
        // PC Always: removed even when an assert below fails (it was left in
        // %TEMP% on every run: fs::remove_dir asks for more than DELETE).
        let mut guard = RemoveOnDrop(Some(directory.clone()));
        let access = creator_directory_access(&directory);
        guard.0 = None;
        remove_protected_directory(&directory).expect("test directory should be removed");
        assert!(!directory.exists(), "test directory should be gone");
        let expected = if elevated {
            FILE_ALL_ACCESS
        } else {
            READ_CONTROL
        };
        assert_eq!(
            access.expect("the created directory's access should be checked"),
            (true, expected.0),
            "only elevated administrators may modify the protected directory"
        );
    }

    /// Deletes [path] asking for nothing but DELETE, which the parent's
    /// DELETE_CHILD (the user's own temp folder) grants although the
    /// directory's DACL gives its non-elevated creator only READ_CONTROL.
    /// `fs::remove_dir` (and any CreateFileW open) is refused: CreateFileW
    /// always adds FILE_READ_ATTRIBUTES, which that DACL does not grant, so
    /// the folder was left in %TEMP% on every run. NtOpenFile adds nothing;
    /// FILE_DELETE_ON_CLOSE removes the folder when the handle is closed.
    fn remove_protected_directory(path: &Path) -> ResultType<()> {
        use windows::{
            core::PWSTR,
            Wdk::{
                Foundation::{NtClose, OBJECT_ATTRIBUTES},
                Storage::FileSystem::{
                    NtOpenFile, FILE_DELETE_ON_CLOSE, FILE_DIRECTORY_FILE,
                    FILE_OPEN_FOR_BACKUP_INTENT, FILE_OPEN_REPARSE_POINT,
                },
            },
            Win32::{
                Foundation::{OBJ_CASE_INSENSITIVE, UNICODE_STRING},
                Storage::FileSystem::{DELETE, FILE_SHARE_DELETE, FILE_SHARE_READ, FILE_SHARE_WRITE},
                System::IO::IO_STATUS_BLOCK,
            },
        };
        let absolute = path_for_cmd_environment(path)?;
        let mut name: Vec<u16> = format!(r"\??\{absolute}").encode_utf16().collect();
        let bytes = (name.len() * 2) as u16;
        name.push(0);
        let unicode = UNICODE_STRING {
            Length: bytes,
            MaximumLength: bytes + 2,
            Buffer: PWSTR(name.as_mut_ptr()),
        };
        let attributes = OBJECT_ATTRIBUTES {
            Length: mem::size_of::<OBJECT_ATTRIBUTES>() as u32,
            ObjectName: &unicode,
            Attributes: OBJ_CASE_INSENSITIVE,
            ..Default::default()
        };
        let mut handle = HANDLE::default();
        let mut io = IO_STATUS_BLOCK::default();
        let status = unsafe {
            NtOpenFile(
                &mut handle,
                DELETE.0,
                &attributes,
                &mut io,
                (FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE).0,
                (FILE_DIRECTORY_FILE
                    | FILE_OPEN_FOR_BACKUP_INTENT
                    | FILE_OPEN_REPARSE_POINT
                    | FILE_DELETE_ON_CLOSE)
                    .0,
            )
        };
        if status.is_err() {
            bail!(
                "NtOpenFile for delete failed with NTSTATUS {:#010x}: {}",
                status.0 as u32,
                path.display()
            );
        }
        unsafe {
            let _ = NtClose(handle);
        }
        Ok(())
    }

    /// Removes the test directory if the test panics before its own removal.
    struct RemoveOnDrop(Option<PathBuf>);

    impl Drop for RemoveOnDrop {
        fn drop(&mut self) {
            if let Some(path) = self.0.take() {
                let _ = remove_protected_directory(&path);
            }
        }
    }

    fn creator_directory_access(path: &Path) -> ResultType<(bool, u32)> {
        let wide_path = wide_string(path_for_cmd_environment(path)?);
        let mut descriptor = PSECURITY_DESCRIPTOR::default();
        unsafe {
            GetNamedSecurityInfoW(
                PCWSTR(wide_path.as_ptr()),
                SE_FILE_OBJECT,
                OWNER_SECURITY_INFORMATION | GROUP_SECURITY_INFORMATION | DACL_SECURITY_INFORMATION,
                None,
                None,
                None,
                None,
                &mut descriptor,
            )
            .ok()?;
        }
        let _descriptor = unsafe { Owned::new(HLOCAL(descriptor.0)) };
        let token = creator_impersonation_token()?;
        let mapping = GENERIC_MAPPING {
            GenericRead: FILE_GENERIC_READ.0,
            GenericWrite: FILE_GENERIC_WRITE.0,
            GenericExecute: FILE_GENERIC_EXECUTE.0,
            GenericAll: FILE_ALL_ACCESS.0,
        };
        let mut privileges = PRIVILEGE_SET::default();
        let mut privilege_size = mem::size_of::<PRIVILEGE_SET>() as u32;
        let mut granted = 0;
        let mut allowed = BOOL::default();
        unsafe {
            AccessCheck(
                descriptor,
                *token,
                MAXIMUM_ALLOWED,
                &mapping,
                Some(&mut privileges),
                &mut privilege_size,
                &mut granted,
                &mut allowed,
            )?;
        }
        Ok((allowed.as_bool(), granted))
    }

    fn creator_impersonation_token() -> ResultType<Owned<HANDLE>> {
        let mut token = HANDLE::default();
        unsafe {
            OpenProcessToken(
                GetCurrentProcess(),
                TOKEN_QUERY | TOKEN_DUPLICATE,
                &mut token,
            )?
        };
        let token = unsafe { Owned::new(token) };
        let mut impersonation = HANDLE::default();
        unsafe { DuplicateToken(*token, SecurityImpersonation, &mut impersonation)? };
        Ok(unsafe { Owned::new(impersonation) })
    }
}
