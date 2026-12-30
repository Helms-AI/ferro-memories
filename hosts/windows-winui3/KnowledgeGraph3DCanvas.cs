using Microsoft.UI;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Windows.UI;

namespace FerroMemories.Windows;

public enum GraphTopology
{
    Constellation,
    Radial,
    Layered,
    ForceSphere
}

public readonly record struct Vec3(double X, double Y, double Z);

public sealed record ProjectedGraphNode(
    string AtomId,
    string Title,
    double ScreenX,
    double ScreenY,
    double Depth,
    double Radius,
    bool Highlighted,
    bool OnPath
);

/// <summary>
/// 3D perspective Knowledge Graph Explorer rendered onto a WinUI 3 XAML Canvas.
/// Supports orbit, zoom, 4 topologies, live search filter, and BFS shortest-path highlighting.
/// </summary>
public sealed class KnowledgeGraph3DCanvas
{
    public double Yaw { get; private set; } = 0.4;
    public double Pitch { get; private set; } = 0.25;
    public double Zoom { get; private set; } = 1.0;
    public GraphTopology Topology { get; set; } = GraphTopology.Constellation;
    public string SearchQuery { get; set; } = "";
    public string? SelectedId { get; set; }
    public string? PathTargetId { get; set; }
    public bool IsDark { get; set; } = true;

    public void Orbit(double dx, double dy)
    {
        Yaw += dx * 0.01;
        Pitch = Math.Clamp(Pitch + dy * 0.01, -1.35, 1.35);
    }

    public void SetZoom(double factor) => Zoom = Math.Clamp(factor, 0.35, 3.5);

    public static List<string> FindShortestPath(IReadOnlyList<GraphEdge> edges, string startId, string goalId)
    {
        if (startId == goalId) return [startId];
        var adj = new Dictionary<string, List<string>>(StringComparer.Ordinal);
        foreach (var e in edges)
        {
            if (!adj.TryGetValue(e.FromId, out var a)) adj[e.FromId] = a = [];
            if (!adj.TryGetValue(e.ToId, out var b)) adj[e.ToId] = b = [];
            a.Add(e.ToId);
            b.Add(e.FromId);
        }
        var queue = new Queue<List<string>>();
        var visited = new HashSet<string>(StringComparer.Ordinal) { startId };
        queue.Enqueue([startId]);
        while (queue.Count > 0)
        {
            var path = queue.Dequeue();
            var cur = path[^1];
            if (!adj.TryGetValue(cur, out var neighbors)) continue;
            foreach (var nxt in neighbors)
            {
                if (nxt == goalId) return [.. path, nxt];
                if (visited.Add(nxt)) queue.Enqueue([.. path, nxt]);
            }
        }
        return [];
    }

    public Dictionary<string, Vec3> ComputeLayout(IReadOnlyList<MemoryAtom> atoms)
    {
        var pos = new Dictionary<string, Vec3>(StringComparer.Ordinal);
        var n = atoms.Count;
        if (n == 0) return pos;
        var golden = Math.PI * (3.0 - Math.Sqrt(5.0));
        for (var i = 0; i < n; i++)
        {
            var a = atoms[i];
            var angle = (2.0 * Math.PI * i) / Math.Max(1, n);
            pos[a.Id] = Topology switch
            {
                GraphTopology.Radial => new Vec3((0.8 + (int)a.Ring * 0.9) * Math.Cos(angle), ((i % 3) - 1) * 0.45, (0.8 + (int)a.Ring * 0.9) * Math.Sin(angle)),
                GraphTopology.Layered => new Vec3(1.6 * Math.Cos(angle), ((int)a.Ring - 1.5) * 1.1, 1.6 * Math.Sin(angle)),
                GraphTopology.ForceSphere => ForcePoint(i, n, golden),
                _ => new Vec3((1.1 + (i % 4) * 0.55) * Math.Cos(angle), Math.Sin(angle * 2.0) * 0.9, (1.1 + (i % 4) * 0.55) * Math.Sin(angle)),
            };
        }
        return pos;
    }

    private static Vec3 ForcePoint(int i, int n, double golden)
    {
        var y = n > 1 ? 1.0 - (i / (double)(n - 1)) * 2.0 : 0.0;
        var r = Math.Sqrt(Math.Max(0.0, 1.0 - y * y));
        var theta = golden * i;
        return new Vec3(Math.Cos(theta) * r * 2.1, y * 2.1, Math.Sin(theta) * r * 2.1);
    }

    public void Render(Canvas canvas, IReadOnlyList<MemoryAtom> atoms, IReadOnlyList<GraphEdge> edges, double width, double height)
    {
        canvas.Children.Clear();
        canvas.Background = new SolidColorBrush(IsDark ? Color.FromArgb(255, 11, 13, 18) : Color.FromArgb(255, 248, 250, 252));
        if (atoms.Count == 0) return;

        var layout = ComputeLayout(atoms);
        var pathNodes = new HashSet<string>(StringComparer.Ordinal);
        if (SelectedId is not null && PathTargetId is not null)
        {
            foreach (var id in FindShortestPath(edges, SelectedId, PathTargetId)) pathNodes.Add(id);
        }

        var cy = Math.Cos(Yaw);
        var sy = Math.Sin(Yaw);
        var cp = Math.Cos(Pitch);
        var sp = Math.Sin(Pitch);
        var focal = Math.Min(width, height) * 0.45 * Zoom;
        var q = SearchQuery.Trim().ToLowerInvariant();
        var projected = new Dictionary<string, ProjectedGraphNode>(StringComparer.Ordinal);
        var ordered = new List<ProjectedGraphNode>(atoms.Count);

        foreach (var a in atoms)
        {
            var v = layout[a.Id];
            var rx = v.X * cy - v.Z * sy;
            var rz = v.X * sy + v.Z * cy;
            var ry = v.Y * cp - rz * sp;
            var rz2 = v.Y * sp + rz * cp;
            var depth = rz2 + 5.2;
            var scale = focal / Math.Max(0.6, depth);
            var hl = q.Length == 0 || a.Title.Contains(q, StringComparison.OrdinalIgnoreCase) || a.Summary.Contains(q, StringComparison.OrdinalIgnoreCase);
            var node = new ProjectedGraphNode(
                a.Id,
                a.Title,
                width * 0.5 + rx * scale,
                height * 0.5 - ry * scale,
                depth,
                Math.Clamp((5.5 + a.SynapticWeight * 6.0) * (scale / 100.0), 4.0, 16.0),
                hl,
                pathNodes.Contains(a.Id)
            );
            projected[a.Id] = node;
            ordered.Add(node);
        }

        var accent = new SolidColorBrush(IsDark ? Color.FromArgb(255, 220, 38, 38) : Color.FromArgb(255, 185, 28, 28));
        var edgeBrush = new SolidColorBrush(IsDark ? Color.FromArgb(255, 51, 65, 85) : Color.FromArgb(255, 203, 213, 225));
        var nodeBrush = new SolidColorBrush(IsDark ? Color.FromArgb(255, 96, 165, 250) : Color.FromArgb(255, 29, 78, 216));
        var textBrush = new SolidColorBrush(IsDark ? Color.FromArgb(255, 241, 245, 249) : Color.FromArgb(255, 15, 23, 42));

        foreach (var e in edges)
        {
            if (!projected.TryGetValue(e.FromId, out var nf) || !projected.TryGetValue(e.ToId, out var nt)) continue;
            var onPath = nf.OnPath && nt.OnPath;
            canvas.Children.Add(new Line
            {
                X1 = nf.ScreenX,
                Y1 = nf.ScreenY,
                X2 = nt.ScreenX,
                Y2 = nt.ScreenY,
                Stroke = onPath ? accent : edgeBrush,
                StrokeThickness = onPath ? 2.2 : 1.0,
            });
        }

        foreach (var n in ordered.OrderByDescending(x => x.Depth))
        {
            var dot = new Ellipse
            {
                Width = n.Radius * 2.0,
                Height = n.Radius * 2.0,
                Fill = (n.OnPath || n.AtomId == SelectedId) ? accent : nodeBrush,
                Opacity = (n.Highlighted || n.OnPath) ? 1.0 : 0.25,
            };
            Canvas.SetLeft(dot, n.ScreenX - n.Radius);
            Canvas.SetTop(dot, n.ScreenY - n.Radius);
            canvas.Children.Add(dot);

            if (n.Highlighted || n.OnPath)
            {
                var lbl = new TextBlock
                {
                    Text = n.Title.Length > 26 ? n.Title[..26] : n.Title,
                    FontSize = 11,
                    Foreground = textBrush,
                };
                Canvas.SetLeft(lbl, n.ScreenX + n.Radius + 4);
                Canvas.SetTop(lbl, n.ScreenY - 8);
                canvas.Children.Add(lbl);
            }
        }
    }
}
