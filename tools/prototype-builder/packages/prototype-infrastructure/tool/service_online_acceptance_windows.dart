import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as path;
import 'service_online_acceptance_project.dart';

/// 独立小launcher持有Job；PowerShell只做短编译，不能占用业务进程的stdin。
Future<(String, List<String>)> serviceOnlineWindowsLaunch(
    String evidence,
    String label,
    String executable,
    List<String> arguments,
    String cwd,
    Future<void> Function(String, List<String>, String) compile) async {
  final source = File(path.join(evidence, 'OwnedAcceptanceCommand.cs'));
  final bootstrap = File(path.join(evidence, 'build-owned-command.ps1'));
  final binary = File(path.join(evidence, 'OwnedAcceptanceCommand.exe'));
  final manifest = File(path.join(evidence, 'launcher-artifact.json'));
  for (final entry in {source: _source, bootstrap: _bootstrap}.entries) {
    if (await entry.key.exists()) {
      onlineRequire(
          (await entry.key.readAsString()).replaceFirst('\uFEFF', '') ==
              entry.value,
          'launcher-source-changed');
    } else {
      await entry.key.create(exclusive: true);
      await entry.key.writeAsBytes(
          [0xef, 0xbb, 0xbf, ...utf8.encode(entry.value)],
          flush: true);
    }
  }
  if (!await binary.exists()) {
    onlineRequire(!await manifest.exists(), 'partial-launcher-artifact');
    await compile(
        'powershell.exe',
        [
          '-NoProfile',
          '-NonInteractive',
          '-WindowStyle',
          'Hidden',
          '-File',
          bootstrap.path,
          source.path,
          binary.path
        ],
        cwd);
    onlineRequire(await binary.exists(), 'launcher-binary-not-created');
    await manifest.writeAsString(
        jsonEncode({
          'sourceSha256': sha256.convert(await source.readAsBytes()).toString(),
          'binarySha256': sha256.convert(await binary.readAsBytes()).toString(),
        }),
        flush: true);
  }
  final recorded = jsonDecode(await manifest.readAsString()) as Map;
  onlineRequire(
      recorded['sourceSha256'] ==
              sha256.convert(await source.readAsBytes()).toString() &&
          recorded['binarySha256'] ==
              sha256.convert(await binary.readAsBytes()).toString(),
      'launcher-artifact-changed');
  final specification = File(path.join(evidence, '$label.launch.json'));
  await specification.create(exclusive: true);
  await specification.writeAsString(
      jsonEncode(
          {'executable': executable, 'arguments': arguments, 'cwd': cwd}),
      flush: true);
  final input = File(path.join(evidence, '$label.launch.args'));
  await input.create(exclusive: true);
  await input.writeAsString(
      [cwd, executable, ...arguments]
          .map((value) => base64Encode(utf8.encode(value)))
          .join('\n'),
      flush: true);
  return (binary.path, [input.path]);
}

const _bootstrap =
    r'''param([Parameter(Mandatory=$true)][string]$Source, [Parameter(Mandatory=$true)][string]$Output)
$ErrorActionPreference = 'Stop'
try {
    $sourceText = Get-Content -LiteralPath $Source -Raw -Encoding UTF8
    Add-Type -TypeDefinition ($sourceText.Replace('public static class OwnedAcceptanceCommand', 'public static class OwnedAcceptanceBootstrap'))
    [OwnedAcceptanceBootstrap]::BindOwner()
    Add-Type -TypeDefinition $sourceText -OutputAssembly $Output -OutputType ConsoleApplication
    exit 0
} catch {
    [Console]::Error.WriteLine('OWNED_LAUNCHER_BUILD_FAILED')
    exit 88
}
''';

const _source = r'''using System;
using System.IO;
using System.Diagnostics;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading.Tasks;

public static class OwnedAcceptanceCommand {
    [StructLayout(LayoutKind.Sequential)] struct Limits {
        public long ProcessTime, JobTime;
        public uint Flags;
        public UIntPtr MinimumWorkingSet, MaximumWorkingSet;
        public uint ActiveProcessLimit;
        public UIntPtr Affinity;
        public uint Priority, Scheduling;
    }
    [StructLayout(LayoutKind.Sequential)] struct IoCounters {
        public ulong ReadOperations, WriteOperations, OtherOperations, ReadBytes, WriteBytes, OtherBytes;
    }
    [StructLayout(LayoutKind.Sequential)] struct ExtendedLimits {
        public Limits Basic;
        public IoCounters Io;
        public UIntPtr ProcessMemory, JobMemory, PeakProcessMemory, PeakJobMemory;
    }
    [StructLayout(LayoutKind.Sequential)] struct Accounting {
        public long UserTime, KernelTime, PeriodUserTime, PeriodKernelTime;
        public uint PageFaults, TotalProcesses, ActiveProcesses, TerminatedProcesses;
    }
    [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)]
    static extern IntPtr CreateJobObject(IntPtr attributes, string name);
    [DllImport("kernel32.dll", SetLastError=true)]
    static extern bool SetInformationJobObject(IntPtr job, int type, ref ExtendedLimits limits, uint size);
    [DllImport("kernel32.dll", SetLastError=true)]
    static extern bool QueryInformationJobObject(IntPtr job, int type, ref Accounting accounting, uint size, IntPtr length);
    [DllImport("kernel32.dll", SetLastError=true)]
    static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
    // 持有原始handle至launcher进程退出；OS关闭最后handle时终止本job剩余后代。
    static IntPtr ownedJob;
    public static void BindOwner() {
        ownedJob = CreateJobObject(IntPtr.Zero, null);
        if (ownedJob == IntPtr.Zero) throw new InvalidOperationException("OWNED_JOB_CREATE_FAILED");
        var limits = new ExtendedLimits(); limits.Basic.Flags = 0x2000;
        if (!SetInformationJobObject(ownedJob, 9, ref limits, (uint)Marshal.SizeOf(typeof(ExtendedLimits))) ||
            !AssignProcessToJobObject(ownedJob, Process.GetCurrentProcess().Handle)) {
            throw new InvalidOperationException("OWNED_JOB_BIND_FAILED");
        }
    }
    static uint Active() {
        var accounting = new Accounting();
        if (!QueryInformationJobObject(ownedJob, 1, ref accounting, (uint)Marshal.SizeOf(typeof(Accounting)), IntPtr.Zero)) {
            throw new InvalidOperationException("OWNED_JOB_QUERY_FAILED");
        }
        return accounting.ActiveProcesses;
    }
    static string Quote(string value) {
        var output = new StringBuilder("\""); int slashes = 0;
        foreach (char c in value) {
            if (c == '\\') { slashes++; continue; }
            if (c == '"') { output.Append('\\', slashes * 2 + 1).Append(c); slashes = 0; continue; }
            output.Append('\\', slashes).Append(c); slashes = 0;
        }
        return output.Append('\\', slashes * 2).Append('"').ToString();
    }
    public static int Main(string[] args) {
        try {
            if (args.Length != 1) throw new InvalidOperationException("LAUNCH_SPEC_REQUIRED");
            var values = File.ReadAllLines(args[0]).Select(line => Encoding.UTF8.GetString(Convert.FromBase64String(line))).ToArray();
            if (values.Length < 2) throw new InvalidOperationException("LAUNCH_SPEC_INVALID");
            return Run(values[1], values.Skip(2).ToArray(), values[0]);
        } catch (Exception) { Console.Error.WriteLine("OWNED_LAUNCHER_FAILED"); return 88; }
    }
    public static int Run(string executable, string[] arguments, string cwd) {
        BindOwner();
        var info = new ProcessStartInfo(); info.FileName = executable;
        info.Arguments = string.Join(" ", arguments.Select(Quote));
        if (executable.EndsWith(".cmd", StringComparison.OrdinalIgnoreCase)) {
            // 唯一cmd调用是固定Maven参数；拒绝shell控制字符，不把路径/秘密拼进shell。
            if (executable != "mvn.cmd" || arguments.Any(a => !System.Text.RegularExpressions.Regex.IsMatch(a, "^[A-Za-z0-9:_.-]+$"))) {
                throw new InvalidOperationException("UNSAFE_BATCH_ARGUMENT");
            }
            info.FileName = Environment.GetEnvironmentVariable("ComSpec");
            // 已拒绝空白/控制字符；固定命令不套用CRT的双层引号规则给cmd解释。
            info.Arguments = "/d /c mvn.cmd " + string.Join(" ", arguments);
        }
        info.WorkingDirectory = cwd; info.UseShellExecute = false;
        info.CreateNoWindow = true; info.WindowStyle = ProcessWindowStyle.Hidden;
        info.RedirectStandardInput = false; info.RedirectStandardOutput = true; info.RedirectStandardError = true;
        using (var child = Process.Start(info)) {
            Console.Error.WriteLine("OWNED_CHILD_PID " + child.Id);
            var output = child.StandardOutput.BaseStream.CopyToAsync(Console.OpenStandardOutput());
            var errors = child.StandardError.BaseStream.CopyToAsync(Console.OpenStandardError());
            child.WaitForExit();
            // WaitForExit可能先于Job活动计数结算；同一2秒排空预算内等待正常退出通知。
            var drain = Stopwatch.StartNew();
            while (Active() != 1 && drain.Elapsed < TimeSpan.FromSeconds(2)) {
                System.Threading.Thread.Sleep(5);
            }
            if (Active() != 1) { Console.Error.WriteLine("OWNED_DESCENDANTS_STILL_RUNNING"); return 86; }
            var remaining = TimeSpan.FromSeconds(2) - drain.Elapsed;
            if (remaining < TimeSpan.Zero) remaining = TimeSpan.Zero;
            if (!Task.WaitAll(new Task[] { output, errors }, remaining)) {
                Console.Error.WriteLine("OWNED_OUTPUT_DRAIN_FAILED"); return 87;
            }
            return child.ExitCode;
        }
    }
}
''';
