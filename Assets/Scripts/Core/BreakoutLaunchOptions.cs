using System;
using System.Collections.Generic;

namespace GetBricked.Core
{
    /// <summary>
    /// Player command-line switches for tooling. <c>-autopilot</c> lets the attract-mode paddle
    /// steering play real runs so agents can capture gameplay screenshots from a build.
    /// </summary>
    public static class BreakoutLaunchOptions
    {
        public const string AutopilotSwitch = "-autopilot";

        private static bool? isAutopilotEnabled;

        public static bool IsAutopilotEnabled =>
            isAutopilotEnabled ??= HasSwitch(Environment.GetCommandLineArgs(), AutopilotSwitch);

        /// <summary>
        /// False in the browser build: a web page can't close itself, so quit actions are hidden there.
        /// </summary>
        public static bool CanQuitApplication =>
#if UNITY_WEBGL && !UNITY_EDITOR
            false;
#else
            true;
#endif

        public static bool HasSwitch(IReadOnlyList<string> args, string name)
        {
            if (args == null || string.IsNullOrWhiteSpace(name))
            {
                return false;
            }

            for (var index = 0; index < args.Count; index++)
            {
                if (string.Equals(args[index], name, StringComparison.OrdinalIgnoreCase))
                {
                    return true;
                }
            }

            return false;
        }
    }
}
