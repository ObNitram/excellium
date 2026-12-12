namespace Excellium.Relay;

public sealed class RelayOptions
{
    /// A whole workbook travels in one message when a guest joins: 128 MB leaves room for a sheet of several hundred thousand rows.
    public int MaximumMessageBytes { get; set; } = 128 * 1024 * 1024;
}
