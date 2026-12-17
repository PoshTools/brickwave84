#if UNITY_EDITOR
using System.Linq;
using UnityEditor;
using UnityEngine;

namespace GetBricked.EditorTools
{
    /// <summary>
    /// Force-reimports every SVG sprite. The SVG importer rasterizes textured sprites on the GPU, so an import that ran
    /// under <c>-nographics</c> (a batch compile or test run after an editor upgrade or Library rebuild) caches blank
    /// textures. Run it with graphics:
    /// <c>unity-batch.ps1 -Mode method -Method GetBricked.EditorTools.SvgReimport.ReimportAll -Graphics</c>.
    /// </summary>
    public static class SvgReimport
    {
        [MenuItem("Brickwave/Assets/Reimport SVG Sprites")]
        public static void ReimportAll()
        {
            if (SystemInfo.graphicsDeviceType == UnityEngine.Rendering.GraphicsDeviceType.Null)
            {
                throw new System.InvalidOperationException(
                    "SVG sprites need a GPU to import. Run without -nographics (unity-batch.ps1 -Graphics).");
            }

            var paths = AssetDatabase.FindAssets(string.Empty, new[] { "Assets" })
                .Select(AssetDatabase.GUIDToAssetPath)
                .Where(path => path.EndsWith(".svg", System.StringComparison.OrdinalIgnoreCase))
                .Distinct()
                .ToArray();

            AssetDatabase.StartAssetEditing();
            try
            {
                foreach (var path in paths)
                {
                    AssetDatabase.ImportAsset(path, ImportAssetOptions.ForceUpdate);
                }
            }
            finally
            {
                AssetDatabase.StopAssetEditing();
            }

            AssetDatabase.Refresh();
            Debug.Log($"[SvgReimport] Reimported {paths.Length} SVG files on {SystemInfo.graphicsDeviceType}.");
        }
    }
}
#endif
