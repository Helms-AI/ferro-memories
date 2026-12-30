namespace FerroMemories.Windows;

/// <summary>
/// Compatibility facade delegating to real SQLiteBrainStore, GitAndTomlPolicy, and SynapseTransports.
/// </summary>
public sealed class MemoryRouterAndAirlock
{
    public RouteTrace RouteExplain(string path, string gitOrg = "", string branch = "", string harness = "") =>
        GitAndTomlPolicy.RouteExplain([], [], path, gitOrg, "", branch, harness);

    public SynapseEnvelope StageSynapseEnvelope(MemoryAtom atom, string channel, SQLiteBrainStore? store = null) =>
        SynapseTransports.PrepareEnvelope(atom, channel, store);
}
