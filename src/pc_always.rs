//! PC Always setup helpers: the home PC's 6-digit PIN.

use base::config::keys;
use hbb_common::{bail, ResultType};

/// How long setup waits for the freshly started service to accept the PIN.
const SERVICE_WAIT_SECS: u64 = 60;

/// A PC Always PIN is exactly 6 digits.
pub fn is_valid_pin(pin: &str) -> bool {
    pin.len() == 6 && pin.bytes().all(|b| b.is_ascii_digit())
}

/// Makes the PIN the home PC's permanent password and the only way in: no
/// one-time password, no click-to-approve. Called by setup right after the
/// service starts, so it retries until the service answers.
pub fn set_pin_from_setup(pin: &str) -> ResultType<()> {
    if !is_valid_pin(pin) {
        bail!("The PC PIN must be exactly 6 digits");
    }
    let mut last_err = None;
    for _ in 0..SERVICE_WAIT_SECS {
        match crate::ipc::set_permanent_password(pin.to_owned()) {
            Ok(()) => {
                crate::ipc::set_option(keys::OPTION_VERIFICATION_METHOD, "use-permanent-password");
                crate::ipc::set_option(keys::OPTION_APPROVE_MODE, "password");
                return Ok(());
            }
            Err(err) => {
                last_err = Some(err);
                std::thread::sleep(std::time::Duration::from_secs(1));
            }
        }
    }
    match last_err {
        Some(err) => bail!("Could not set the PC PIN: {err}"),
        None => bail!("Could not set the PC PIN"),
    }
}

#[cfg(test)]
mod tests {
    use super::is_valid_pin;

    #[test]
    fn pin_must_be_six_digits() {
        assert!(is_valid_pin("123456"));
        assert!(!is_valid_pin("12345"));
        assert!(!is_valid_pin("1234567"));
        assert!(!is_valid_pin("12a456"));
        assert!(!is_valid_pin(""));
    }
}
