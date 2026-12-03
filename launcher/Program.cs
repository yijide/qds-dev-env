using System;
using System.Diagnostics;
using System.IO;
using System.Text;

// quick-dev-setup 的薄外壳：只负责把参数交给同目录的 qds-install.ps1，并让双击时有个菜单。
// 它不复制文件、不判断宿主目录、不删除任何东西——那些都在 qds-install.ps1 里，只有一份实现。
internal static class Program
{
    private static string ScriptPath()
    {
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        return Path.Combine(dir, "qds-install.ps1");
    }

    private static int Main(string[] args)
    {
        try { Console.OutputEncoding = Encoding.UTF8; } catch { }
        Console.Title = "开发环境 Skill 安装器";

        string ps1 = ScriptPath();
        if (!File.Exists(ps1))
        {
            Console.WriteLine("[FAIL] 找不到 qds-install.ps1。它应与本程序放在同一目录。");
            Pause();
            return 2;
        }

        if (args.Length == 0) { return Menu(ps1); }
        return Run(ps1, args, false);
    }

    private static int Menu(string ps1)
    {
        while (true)
        {
            Console.WriteLine();
            Console.WriteLine("  快速安装开发环境 Skill（quick-dev-setup）");
            Console.WriteLine("  ---------------------------------------------------");
            Console.WriteLine("  1  查看支持的宿主目录（不检测宿主是否安装）");
            Console.WriteLine("  2  安装到 Claude Code（个人级 ~/.claude/skills）");
            Console.WriteLine("  3  安装到 OpenAI Codex（用户级 ~/.agents/skills）");
            Console.WriteLine("  4  体检：发布源、已接入文件、残留事务");
            Console.WriteLine("  5  卸载（按安装回执的精确清单）");
            Console.WriteLine("  6  高级用法说明（项目级安装、演练、Harness/Trae/WorkBuddy）");
            Console.WriteLine("  0  退出");
            Console.WriteLine();
            Console.Write("  请选择：");
            string choice = Console.ReadLine();
            if (choice == null) { return 0; }
            choice = choice.Trim();

            int code;
            switch (choice)
            {
                case "1": code = Run(ps1, new[] { "-Action", "List" }, true); break;
                // 不传 -Yes：确认这一步要留给用户，脚本会打印目标目录再问一次。
                case "2": code = Run(ps1, new[] { "-Action", "Install", "-HostName", "claude", "-Scope", "user" }, true); break;
                case "3": code = Run(ps1, new[] { "-Action", "Install", "-HostName", "codex", "-Scope", "user" }, true); break;
                case "4": code = Run(ps1, new[] { "-Action", "Doctor" }, true); break;
                case "5": code = UninstallMenu(ps1); break;
                case "6": ShowAdvanced(); code = 0; break;
                case "0":
                case "q": return 0;
                default: Console.WriteLine("  没有这个选项。"); continue;
            }
            if (code != 0) { Console.WriteLine("  （该操作返回码 " + code + "，详见上面的输出）"); }
        }
    }

    // 卸载先让用户看清装了哪个宿主、装在哪，再问要卸哪一个；仍然不传 -Yes。
    private static int UninstallMenu(string ps1)
    {
        Console.WriteLine();
        Console.WriteLine("  当前状态：");
        Run(ps1, new[] { "-Action", "List" }, false);
        Console.WriteLine("  1  Claude Code（个人级）");
        Console.WriteLine("  2  OpenAI Codex（用户级）");
        Console.WriteLine("  0  取消");
        Console.Write("  要卸载哪一个：");
        string pick = Console.ReadLine();
        if (pick == null) { return 0; }
        switch (pick.Trim())
        {
            case "1": return PauseThen(ps1, new[] { "-Action", "Uninstall", "-HostName", "claude", "-Scope", "user" });
            case "2": return PauseThen(ps1, new[] { "-Action", "Uninstall", "-HostName", "codex", "-Scope", "user" });
            default: Console.WriteLine("  已取消。"); return 0;
        }
    }

    private static int PauseThen(string ps1, string[] args)
    {
        int code = Run(ps1, args, false);
        Pause();
        return code;
    }

    private static void ShowAdvanced()
    {
        Console.WriteLine();
        Console.WriteLine("  这个外壳只做了“双击可用”，完整能力在 qds-install.ps1：");
        Console.WriteLine("    项目级安装： 开发环境助手-Skill接入器.exe -Action Install -HostName claude -Scope project -ProjectPath D:\\my-app");
        Console.WriteLine("    先看计划：   开发环境助手-Skill接入器.exe -Action Install -HostName codex -Scope user -DryRun");
        Console.WriteLine("    体检：       开发环境助手-Skill接入器.exe -Action Doctor");
        Console.WriteLine("    卸载：       开发环境助手-Skill接入器.exe -Action Uninstall -HostName claude -Scope user -Yes");
        Console.WriteLine();
        Console.WriteLine("  项目级安装必须显式给 -ProjectPath：不指定时脚本会直接报错，");
        Console.WriteLine("  不会把 Skill 悄悄装到你碰巧所在的目录。");
        Console.WriteLine("  Harness / Trae / WorkBuddy 没有可确认的官方目录，安装器不猜路径，");
        Console.WriteLine("  会在输出里给出“显式读取目录”的接入话术。");
        Console.WriteLine("  任何情况下它都不会：装软件、改环境变量、要管理员权限、按名字批量删目录。");
        Pause();
    }

    private static int Run(string ps1, string[] args, bool pauseAfter)
    {
        var sb = new StringBuilder();
        sb.Append("-NoProfile -File \"").Append(ps1).Append('"');
        foreach (string a in args) { sb.Append(' ').Append(Quote(a)); }

        var info = new ProcessStartInfo(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), @"WindowsPowerShell\v1.0\powershell.exe"), sb.ToString());
        info.UseShellExecute = false;
        // A reserved child-exit envelope proves qds-install.ps1 reached its own result handler.
        // PowerShell policy/startup errors do not return this envelope. Preserve the public 0..3 codes.
        info.EnvironmentVariables["QDS_LAUNCHER_PROTOCOL"] = "qds-result-v1";
        int code = 2;
        try
        {
            using (Process p = Process.Start(info))
            {
                if (p == null) { Console.WriteLine("[FAIL] 无法启动 powershell.exe"); }
                else
                {
                    p.WaitForExit();
                    code = DecodeResult(p.ExitCode);
                }
            }
        }
        catch (Exception ex)
        {
            Console.WriteLine("[FAIL] 调用安装脚本失败：" + ex.Message);
            code = 2;
        }
        if (pauseAfter) { Pause(); }
        return code;
    }

    private static int DecodeResult(int childCode)
    {
        if (childCode >= 22800 && childCode <= 22803)
        {
            int result = childCode - 22800;
            if (result == 1) { Console.WriteLine("[NOT_APPLIED] 本次操作未执行或被业务条件拒绝；这不等于安全策略阻断。详见上方原因。"); }
            else if (result == 2) { Console.WriteLine("[FAIL] 脚本报告操作失败或安全检查拒绝。保留现场，详见上方原因。"); }
            else if (result == 3) { Console.WriteLine("[ATTENTION] 事务或清理状态需要核验；不要盲目重试或删除日志、备份。"); }
            return result;
        }
        Console.WriteLine("[FAIL] 未收到安装脚本的受控完成结果（子进程退出码 " + childCode + "）。不能据此判断是执行策略、参数还是启动错误，也不能确认成功。");
        Console.WriteLine("若上方明确报告安全策略阻断，请停止并按组织允许的签名/运行流程处理；不绕过保护。");
        // A raw zero is not a successful protocol completion. Otherwise retain the raw failure.
        return childCode == 0 ? 2 : childCode;
    }

    // 按 Windows 命令行规则加引号：反斜杠只在引号前和参数末尾才需要成对加倍。
    private static string Quote(string value)
    {
        if (value == null || value.Length == 0) { return "\"\""; }
        if (value.IndexOfAny(new[] { ' ', '\t', '"', '\v' }) < 0) { return value; }

        var sb = new StringBuilder("\"");
        int backslashes = 0;
        foreach (char c in value)
        {
            if (c == '\\') { backslashes++; continue; }
            if (c == '"')
            {
                sb.Append('\\', backslashes * 2 + 1);
                sb.Append('"');
                backslashes = 0;
                continue;
            }
            if (backslashes > 0) { sb.Append('\\', backslashes); backslashes = 0; }
            sb.Append(c);
        }
        if (backslashes > 0) { sb.Append('\\', backslashes * 2); }
        sb.Append('"');
        return sb.ToString();
    }

    private static void Pause()
    {
        Console.WriteLine();
        Console.Write("按回车继续…");
        Console.ReadLine();
    }
}
