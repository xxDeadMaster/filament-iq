import Foundation

/// The few MQTT 3.1.1 messages that are needed to listen to a printer.
public enum MQTTMessage {
    public enum Incoming: Equatable, Sendable {
        /// Zero means accepted. Four and five mean a wrong access code.
        case connected(code: UInt8)
        case subscribed(accepted: Bool)
        case message(topic: String, body: Data)
        case other
    }

    public static func connect(clientID: String, user: String, password: String, keepAlive: UInt16 = 60) -> Data {
        var body = field("MQTT")
        body.append(contentsOf: [4, 0b1100_0010])
        body.append(contentsOf: bytes(keepAlive))
        body += field(clientID) + field(user) + field(password)
        return packet(0x10, body)
    }

    public static func subscribe(_ topic: String) -> Data { packet(0x82, Data(bytes(1)) + field(topic) + Data([0])) }

    public static func publish(_ text: String, to topic: String) -> Data { packet(0x30, field(topic) + Data(text.utf8)) }

    public static let ping = Data([0xC0, 0])

    /// Takes one complete message from the front of the buffer. Nil means that more data is needed.
    public static func next(from buffer: inout Data) -> Incoming? {
        let raw = [UInt8](buffer.prefix(5))
        guard raw.count >= 2 else { return nil }
        var length = 0, used = 1, shift = 0
        while true {
            guard used < raw.count else {
                // Five bytes that never end the length are not MQTT.
                if raw.count == 5 { buffer.removeAll(); return .other }
                return nil
            }
            let byte = raw[used]
            used += 1
            length |= Int(byte & 0x7F) << shift
            shift += 7
            if byte & 0x80 == 0 { break }
        }
        guard buffer.count >= used + length else { return nil }
        let body = [UInt8](buffer.dropFirst(used).prefix(length))
        buffer = Data(buffer.dropFirst(used + length))
        switch raw[0] >> 4 {
        case 2 where body.count >= 2: return .connected(code: body[1])
        case 9 where body.count >= 3: return .subscribed(accepted: body[2] != 0x80)
        case 3 where body.count >= 2:
            let topicEnd = 2 + (Int(body[0]) << 8 | Int(body[1]))
            // Messages with a delivery guarantee carry two more bytes.
            let start = topicEnd + (raw[0] & 0b0110 == 0 ? 0 : 2)
            guard start <= body.count else { return .other }
            return .message(topic: String(decoding: body[2..<topicEnd], as: UTF8.self), body: Data(body[start...]))
        default: return .other
        }
    }

    private static func bytes(_ value: UInt16) -> [UInt8] { [UInt8(value >> 8), UInt8(value & 0xFF)] }

    private static func field(_ text: String) -> Data {
        let content = Data(text.utf8.prefix(65_535))
        return Data(bytes(UInt16(content.count))) + content
    }

    private static func packet(_ kind: UInt8, _ body: Data) -> Data {
        var result = Data([kind])
        var length = body.count
        repeat {
            var byte = UInt8(length % 128)
            length /= 128
            if length > 0 { byte |= 0x80 }
            result.append(byte)
        } while length > 0
        return result + body
    }
}
