#if UNITY_EDITOR
using System;
using System.IO;
using System.Linq;
using UnityEditor;
using UnityEditor.Build.Reporting;
using UnityEngine;

namespace GetBricked.EditorTools
{
    /// <summary>
    /// Release player builds shared with the PoshTools/game-skills tooling (unity-batch and web-package skills):
    /// <c>-executeMethod GetBricked.EditorTools.BuildCommands.ReleaseWeb</c>.
    /// Local Windows builds and the MSI keep using <see cref="VsCodeBuildTargets"/>.
    /// <para>
    /// <c>-buildPath &lt;path&gt;</c> overrides the output folder. On success the build logs
    /// <c>[Build] Built &lt;path&gt;</c>; a failure throws, so a batch run exits with code 1.
    /// </para>
    /// </summary>
    public static class BuildCommands
    {
        /// <summary>
        /// The browser build for posh.games. Player Settings keep Brotli compression with decompression fallback and
        /// hashed file names off; the web-package skill packages it and the r2-publish skill uploads it.
        /// </summary>
        [MenuItem("Brickwave/Build/Release/Web")]
        public static void ReleaseWeb() =>
            Build(BuildTarget.WebGL, "Builds/Release/Web");

        private static void Build(BuildTarget target, string path, BuildOptions options = BuildOptions.None)
        {
            var group = BuildPipeline.GetBuildTargetGroup(target);
            if (!BuildPipeline.IsBuildTargetSupported(group, target))
            {
                throw new InvalidOperationException($"{target} build support is not installed. Add it in Unity Hub.");
            }

            var scenes = EditorBuildSettings.scenes.Where(scene => scene.enabled).Select(scene => scene.path).ToArray();
            if (scenes.Length == 0)
            {
                throw new InvalidOperationException("No scenes are enabled in the build settings.");
            }

            VsCodeBuildTargets.ApplyInstallerVersion();

            path = Argument("-buildPath") ?? path;
            var report = BuildPipeline.BuildPlayer(new BuildPlayerOptions
            {
                scenes = scenes,
                locationPathName = path,
                target = target,
                targetGroup = group,
                options = options,
            });

            if (report.summary.result != BuildResult.Succeeded)
            {
                throw new Exception($"{target} build failed: {report.summary.result}, {report.summary.totalErrors} errors.");
            }

            RemoveDoNotShipFolders(target == BuildTarget.WebGL ? path : Path.GetDirectoryName(path));
            Debug.Log($"[Build] Built {Path.GetFullPath(path)} ({report.summary.totalSize / (1024 * 1024)} MB, " +
                      $"{report.summary.totalTime.TotalSeconds:0} s)");
        }

        /// <summary>Unity's debug folders next to a player must not reach players: Burst debug info, IL2CPP backups.</summary>
        private static void RemoveDoNotShipFolders(string folder)
        {
            if (string.IsNullOrEmpty(folder) || !Directory.Exists(folder))
            {
                return;
            }

            foreach (var directory in Directory.GetDirectories(folder))
            {
                var name = Path.GetFileName(directory);
                if (name.EndsWith("_BackUpThisFolder_ButDontShipItWithYourGame")
                    || name.EndsWith("_BurstDebugInformation_DoNotShip"))
                {
                    Directory.Delete(directory, true);
                }
            }
        }

        private static string Argument(string name)
        {
            var args = Environment.GetCommandLineArgs();
            var index = Array.IndexOf(args, name);
            return index >= 0 && index + 1 < args.Length ? args[index + 1] : null;
        }
    }
}
#endif
