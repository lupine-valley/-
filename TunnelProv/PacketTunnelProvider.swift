import Foundation
import NetworkExtension
import os.log

/// Loopback packet tunnel.
///
/// The device transport in the host app connects to 10.7.0.1:49152. That address only
/// exists once *something* answers on the far side of a utun interface. This provider
/// creates that interface and reflects every packet straight back:
///
///   app -> 10.7.0.1  -->  [tunnel]  src/dst swapped  -->  back to the app
///
/// No TCP stack is implemented here on purpose. Swapping IPv4 source and destination
/// turns an outbound SYN into an inbound SYN-ACK from the peer the app expects, so the
/// kernel's own TCP stack on the app side completes the handshake. This is the same
/// mechanism LocalDevVPN and the WrapPin tunnel use, and it is why only a single /32
/// route is installed: nothing else may be captured or the device loses connectivity.
final class PacketTunnelProvider: NEPacketTunnelProvider {

    private static let log = OSLog(subsystem: "dev.carrierselector.ios.TunnelProv", category: "loopback")

    private let queue = DispatchQueue(label: "dev.carrierselector.ios.TunnelProv.flow")
    private var running = false

    // MARK: - Lifecycle

    override func startTunnel(options: [String: NSObject]?,
                              completionHandler: @escaping (Error?) -> Void) {
        let config = (protocolConfiguration as? NETunnelProviderProtocol)?.providerConfiguration ?? [:]
        let iface = Self.address(config["tunnelIfaceIP"] as? String, fallback: "10.7.0.1")
        let peer = Self.address(config["tunnelPeerIP"] as? String, fallback: "10.7.0.2")
        let prefix = Self.prefixLength(config["tunnelPrefix"] as? Int, fallback: 32)
        let mtu = Self.mtuValue(config["tunnelMTU"] as? Int, fallback: 1400)

        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: peer)
        let ipv4 = NEIPv4Settings(addresses: [iface], subnetMasks: [Self.mask(prefix)])
        ipv4.includedRoutes = [NEIPv4Route(destinationAddress: iface, subnetMask: Self.mask(prefix))]
        ipv4.excludedRoutes = [NEIPv4Route.default()]
        settings.ipv4Settings = ipv4
        // iOS 26 SDK types NEPacketTunnelNetworkSettings.mtu as NSNumber?.
        settings.mtu = NSNumber(value: mtu)
        // No DNS settings on purpose: the loopback must never become the resolver.

        os_log("start iface=%{public}@/%d peer=%{public}@ mtu=%d",
               log: Self.log, type: .default, iface, prefix, peer, mtu)

        setTunnelNetworkSettings(settings) { [weak self] error in
            guard let self else { return }
            if let error {
                os_log("setTunnelNetworkSettings failed: %{public}@",
                       log: Self.log, type: .error, error.localizedDescription)
                completionHandler(error)
                return
            }
            self.running = true
            self.pump()
            completionHandler(nil)
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason,
                             completionHandler: @escaping () -> Void) {
        running = false
        os_log("stop reason=%d", log: Self.log, type: .default, reason.rawValue)
        completionHandler()
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        // The host app asks for a liveness answer without opening a socket.
        if let text = String(data: messageData, encoding: .utf8), text == "ping" {
            completionHandler?(Data("pong".utf8))
            return
        }
        completionHandler?(nil)
    }

    // MARK: - Reflection

    private func pump() {
        guard running else { return }
        packetFlow.readPackets { [weak self] packets, protocols in
            guard let self, self.running else { return }
            var replies: [Data] = []
            replies.reserveCapacity(packets.count)
            for packet in packets {
                if let reflected = Self.reflect(packet) { replies.append(reflected) }
            }
            if !replies.isEmpty {
                self.packetFlow.writePackets(replies, withProtocols: protocols)
            }
            self.pump()
        }
    }

    /// Swap IPv4 source and destination in place and repair the header checksum.
    /// Returns nil for anything that is not a well-formed IPv4 packet with a full header,
    /// which is dropped rather than forwarded: forwarding it would leak traffic.
    static func reflect(_ packet: Data) -> Data? {
        guard packet.count >= 20 else { return nil }
        var bytes = [UInt8](packet)
        guard bytes[0] >> 4 == 4 else { return nil }
        let headerLength = Int(bytes[0] & 0x0F) * 4
        guard headerLength >= 20, headerLength <= bytes.count else { return nil }

        // Bytes 12..15 = source, 16..19 = destination.
        for i in 0..<4 {
            let source = bytes[12 + i]
            bytes[12 + i] = bytes[16 + i]
            bytes[16 + i] = source
        }

        // Recompute the header checksum (bytes 10..11) over the header words only.
        bytes[10] = 0
        bytes[11] = 0
        var sum: UInt32 = 0
        var index = 0
        while index < headerLength {
            sum += UInt32(bytes[index]) << 8 | UInt32(bytes[index + 1])
            index += 2
        }
        while sum >> 16 != 0 { sum = (sum & 0xFFFF) + (sum >> 16) }
        let checksum = UInt16(~sum & 0xFFFF)
        bytes[10] = UInt8(checksum >> 8)
        bytes[11] = UInt8(checksum & 0xFF)

        return Data(bytes)
    }

    // MARK: - Configuration helpers

    private static func address(_ raw: String?, fallback: String) -> String {
        guard let raw, isValidIPv4(raw) else { return fallback }
        return raw
    }

    private static func isValidIPv4(_ text: String) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { part in
            guard let value = Int(part), (0...255).contains(value) else { return false }
            return String(value) == part
        }
    }

    private static func prefixLength(_ raw: Int?, fallback: Int) -> Int {
        guard let raw else { return fallback }
        // A prefix wider than /24 would swallow real traffic on the device.
        return (24...32).contains(raw) ? raw : fallback
    }

    private static func mtuValue(_ raw: Int?, fallback: Int) -> Int {
        guard let raw else { return fallback }
        return (576...1500).contains(raw) ? raw : fallback
    }

    private static func mask(_ prefix: Int) -> String {
        let clamped = min(max(prefix, 0), 32)
        // Build octet by octet from the bit count; no wide shifts, no truncation surprises.
        var octets: [String] = []
        var remaining = clamped
        for _ in 0..<4 {
            let bits = min(remaining, 8)
            let value = bits == 0 ? 0 : (0xFF << (8 - bits)) & 0xFF
            octets.append(String(value))
            remaining -= bits
        }
        return octets.joined(separator: ".")
    }
}
