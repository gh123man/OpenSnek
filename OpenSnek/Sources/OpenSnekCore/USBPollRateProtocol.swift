/// Names the USB polling-rate register contract supported by a profile.
public enum USBPollRateProtocol: String, Codable, Hashable, Sendable {
    /// Legacy single-byte `0x00:0x85` / `0x00:0x05` polling register.
    case standard
    /// Extended 8 kHz-base `0x00:0xC0` / `0x00:0x40` polling register.
    case extended
    /// Profile-scoped `0x00:0x8E` / `0x00:0x0E` polling register.
    case profileScoped
}
