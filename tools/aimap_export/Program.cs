// Lists the AI map files of RE4 (full game) found in the PAK files, and with
// "export <regex>" writes matching maps as JSON: nodes (centre position) and links.
// Usage: aimap_export list [regex]   |   aimap_export export <regex> <outdir>
using System.Text.Json;
using System.Text.RegularExpressions;
using ReeLib;
using ReeLib.Aimp;

var gamePath = @"C:\Program Files (x86)\Steam\steamapps\common\RESIDENT EVIL 4  BIOHAZARD RE4";
var config = GameConfig.CreateFromRepository(GameIdentifier.re4);
config.GamePath = gamePath;
var env = new Workspace(config);
var files = env.ListFile?.Files ?? [];
Console.WriteLine($"list file: {files.Length} paths");
var mode = args.Length > 0 ? args[0] : "list";
var rx = new Regex(args.Length > 1 ? args[1] : @"\.(aimap|ainvm|aiwayp|aiwaypmgr|ainvmmgr)\.", RegexOptions.IgnoreCase);
var matches = files.Where(f => rx.IsMatch(f)).ToList();
Console.WriteLine($"matches: {matches.Count}");
if (mode == "list") {
    foreach (var f in matches) Console.WriteLine(f);
    return;
}
var outDir = args.Length > 2 ? args[2] : "out";
Directory.CreateDirectory(outDir);
foreach (var path in matches) {
    try {
        using var stream = env.GetFile(path);
        if (stream == null) { Console.WriteLine($"missing: {path}"); continue; }
        var ms = new MemoryStream(); stream.CopyTo(ms); ms.Position = 0;
        var handler = new FileHandler(ms, path);
        var aimp = new AimpFile(env.RszFileOption, handler);
        aimp.Read();
        var groups = new List<object>();
        float[][]? vertices = null;
        foreach (var container in new[] { aimp.mainContent, aimp.secondaryContent }) {
            if (container == null) continue;
            for (int g = 0; g < container.contents.Length; g++) {
                var grp = container.contents[g];
                var nodes = new List<object>();
                for (int i = 0; i < grp.NodeCount; i++) {
                    var c = grp.GetNodeCenter(container, i);
                    var info = i < grp.NodeInfos.Count ? grp.NodeInfos[i] : null;
                    // Triangle corners (indices into the container's vertices):
                    // the shared edge of two linked triangles is the portal a
                    // path crosses (the mod's path smoothing).
                    int[]? tv = grp is ContentGroupTriangle tg
                        ? [tg.Nodes[i].index1, tg.Nodes[i].index2, tg.Nodes[i].index3] : null;
                    nodes.Add(new {
                        i, x = c.X, y = c.Y, z = c.Z,
                        attr = info?.attributes ?? 0,
                        links = info?.Links.Select(l => l.targetNodeIndex).ToArray() ?? [],
                        tv
                    });
                }
                groups.Add(new { type = grp.GetType().Name, count = grp.NodeCount, nodes });
            }
            if (container == aimp.mainContent && container.Vertices != null)
                vertices = container.Vertices.Select(v => new[] { v.Vector3.X, v.Vector3.Y, v.Vector3.Z }).ToArray();
        }
        var name = Regex.Replace(path, @"[\/:]", "_");
        File.WriteAllText(Path.Combine(outDir, name + ".json"), JsonSerializer.Serialize(new {
            path, mapType = aimp.Header.mapType.ToString(), name = aimp.Header.name, groups, vertices }));
        Console.WriteLine($"ok {path}: {groups.Count} groups");
    } catch (Exception e) {
        Console.WriteLine($"fail {path}: {e.Message}");
    }
}
