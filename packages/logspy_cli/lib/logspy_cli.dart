/// The `logspy` command line.
library;

import 'src/io.dart';
import 'src/runner.dart';

/// Runs `logspy` with [args] on the process streams and returns the exit code:
/// 0 ok, 1 failed, 2 not found, 3 timeout, 64 usage.
Future<int> run(List<String> args) => runLogspy(args, CliIo.system());
