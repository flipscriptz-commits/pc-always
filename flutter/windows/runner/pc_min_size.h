#ifndef RUNNER_PC_MIN_SIZE_H_
#define RUNNER_PC_MIN_SIZE_H_

#include <flutter/flutter_view_controller.h>

// PC Always: a minimum window size for secondary windows (remote sessions),
// set from Dart through the "pc_always/min_size" channel with the size the
// window's content really needs. Windows then stops a drag at that size.
void PcMinSizeRegister(flutter::FlutterViewController* controller);

#endif  // RUNNER_PC_MIN_SIZE_H_
