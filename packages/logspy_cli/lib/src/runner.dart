import 'dart:io';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:logspy_mcp/client.dart';

import 'base.dart';
import 'commands/agent.dart';
import 'commands/control.dart';
import 'commands/lab.dart';
import 'commands/read.dart';
import 'commands/recordings.dart';
import 'commands/settings.dart';
import 'commands/system.dart';
import 'io.dart';
import 'schema.dart';
import 'version.dart';

/// The command tree. Everything else (help, schema, completion) reads it.
class LogspyRunner extends CommandRunner<int> {
  LogspyRunner(this.cli)
    : super('logspy', 'Remote debugging for Flutter, from the command line.') {
    argParser
      ..addOption(
        'server',
        abbr: 's',
        help: 'LOGSPY server, host:port. Env: LOGSPY_SERVER.',
      )
      ..addFlag('ssl', negatable: false, help: 'Use https and wss.')
      ..addFlag('no-color', negatable: false, help: 'No colors. Env: NO_COLOR.')
      ..addFlag('version', negatable: false, help: 'Print the version.');
    [
      DevicesCommand(cli),
      LogsCommand(cli),
      ErrorsCommand(cli),
      NetworkCommand(cli),
      RequestCommand(cli),
      RoutesCommand(cli),
      StorageCommand(cli),
      SystemCommand(cli),
      StatusCommand(cli),
      TrackCommand(cli),
      LogspyBranch(cli, 'record', 'Record on a device and upload it.', [
        RecordStartCommand(cli),
        RecordSaveCommand(cli),
        RecordCancelCommand(cli),
      ]),
      ActionsCommand(cli),
      RunCommand(cli),
      LogspyBranch(cli, 'recordings', 'Read the uploaded recordings.', [
        RecordingsListCommand(cli),
        RecordingsShowCommand(cli),
        RecordingsDownloadCommand(cli),
      ]),
      LogspyBranch(cli, 'settings', 'Manage remote server settings.', [
        SettingsGetCommand(cli),
        SettingsSetCommand(cli),
        SettingsResetCommand(cli),
        SettingsSchemaCommand(cli),
        SettingsHistoryCommand(cli),
        SettingsRollbackCommand(cli),
        SettingsPushCommand(cli),
        SettingsTryCommand(cli),
      ]),
      LogspyBranch(cli, 'lab', 'Try redaction, limits and capture rules.', [
        LabRunCommand(cli),
        LabOpenCommand(cli),
      ]),
      ReportCommand(cli),
      WaitCommand(cli),
      OpenCommand(cli),
      LogspyBranch(cli, 'server', 'Run the LOGSPY server with docker.', [
        ServerStartCommand(cli),
        ServerStopCommand(cli),
        ServerStatusCommand(cli),
        ServerLogsCommand(cli),
      ]),
      UseCommand(cli),
      AppToolCommand(
        cli,
        'setup',
        'Prepare the Flutter app here (dart run logspy:setup).',
      ),
      AppToolCommand(
        cli,
        'doctor',
        'Check the app and server (dart run logspy:doctor).',
      ),
      McpCommand(cli),
      LogspyBranch(cli, 'agent', 'Set up AI agents.', [
        AgentInstallCommand(cli),
      ]),
      AgentGuideCommand(cli),
      SchemaCommand(cli, this),
      CompletionCommand(cli, this),
      VersionCommand(cli),
    ].forEach(addCommand);
  }

  final Cli cli;

  @override
  void printUsage() => cli.io.out.writeln(usage);

  @override
  Future<int?> runCommand(ArgResults topLevelResults) async {
    cli
      ..serverOption = topLevelResults.option('server')
      ..sslOption = topLevelResults.flag('ssl')
      ..noColor = topLevelResults.flag('no-color');
    if (topLevelResults.flag('version')) {
      cli.line('logspy $logspyCliVersion');
      return 0;
    }
    return super.runCommand(topLevelResults);
  }
}

/// Runs one command line and returns its exit code.
Future<int> runLogspy(List<String> args, CliIo io) async {
  final cli = Cli(io);
  try {
    return await LogspyRunner(cli).run(args) ?? 0;
  } on UsageException catch (e) {
    cli.note('${e.message}${e.usage.isEmpty ? '' : '\n\n${e.usage}'}');
    return 64;
  } on LogspyNotFoundException catch (e) {
    cli.note(e.message);
    return 2;
  } on LogspyTimeoutException catch (e) {
    cli.note(e.message);
    return 3;
  } on LogspyException catch (e) {
    cli.note(e.message);
    return 1;
  } on FileSystemException catch (e) {
    cli.note('${e.message}: ${e.path}');
    return 1;
  } catch (e) {
    cli.note('Unexpected error: $e');
    return 1;
  } finally {
    await cli.close();
  }
}
