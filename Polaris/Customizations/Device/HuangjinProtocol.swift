import Foundation

/// Port of Polaris-OLD BMSHuangjin.swift (blob d175b8481a1b3644c5c15693aa15b4fb251a04a4).
/// Captured FF04, DD03/DD04 only. No control, login, DD05 or arbitrary write.
final class HuangjinProtocol {
    struct Reading {
        let voltage: Double, current: Double, remaining: Double, capacity: Double
        let soc: Int, cycles: Int, cellCount: Int
        let temperatures: [Int]
        let mos: UInt8
        let protection: UInt16
        let balance: UInt32
        let firmware: String
        let cells: [Double]
    }

    static let basicRequest = Data([0xdd,0xa5,0x03,0,0xff,0xfd,0x77])
    static let cellsRequest = Data([0xdd,0xa5,0x04,0,0xff,0xfc,0x77])
    static func permits(_ data: Data) -> Bool { data == basicRequest || data == cellsRequest }

    private var buffer: [UInt8] = []
    private var pending: UInt8?
    private var requestedAt = 0.0
    private var nextAt = 0.0
    private var next: UInt8 = 3
    private var mainAt = -Double.infinity
    private var auxiliaryAt = -Double.infinity
    private var cellCount = 0
    private var cells: [Double] = []
    private(set) var halted = false

    func reset() {
        buffer.removeAll(); pending = nil; requestedAt = 0; nextAt = 0; next = 3
        mainAt = -.infinity; auxiliaryAt = -.infinity; cellCount = 0; cells = []; halted = false
    }

    func nextRequest(now: Double) -> Data? {
        guard !halted else { return nil }
        if pending != nil {
            if now - requestedAt >= 3 { halted = true; pending = nil; buffer.removeAll() }
            return nil
        }
        guard now >= nextAt else { return nil }
        pending = next; requestedAt = now
        return next == 3 ? Self.basicRequest : Self.cellsRequest
    }

    func append(_ chunk: Data, now: Double) -> Reading? {
        guard !halted, pending != nil, now - requestedAt < 3 else { return nil }
        buffer.append(contentsOf: chunk)
        if buffer.count > 1024 { buffer.removeAll(); return nil }
        var latest: Reading?
        while !buffer.isEmpty {
            guard buffer.first == 0xdd else { buffer.removeFirst(); continue }
            guard buffer.count >= 4 else { break }
            let cmd = buffer[1], status = buffer[2], count = Int(buffer[3]), total = count + 7
            guard cmd == 3 || cmd == 4 else { buffer.removeFirst(); continue }
            if status == 0 && (cmd == 3 && count < 23 || cmd == 4 && (!(2...64).contains(count) || count % 2 != 0)) {
                buffer.removeFirst(); continue
            }
            guard buffer.count >= total else { break }
            let frame = Array(buffer.prefix(total))
            let sum = frame[2..<(4+count)].reduce(UInt16(0)) { $0 &+ UInt16($1) }
            guard frame.last == 0x77, be16(frame, total-3) == UInt16(0) &- sum else { buffer.removeFirst(); continue }
            buffer.removeFirst(total)
            guard pending == cmd, status == 0 else { continue }
            let d = Array(frame[4..<(4+count)])
            if cmd == 3 {
                let n = Int(d[21]), ntc = Int(d[22])
                guard (1...32).contains(n), ntc <= 16, count >= 23+ntc*2, d[19] <= 100, be16(d,0)>0 else { continue }
                if cellCount != n || now-auxiliaryAt > 5 { cells = [] }
                cellCount = n; mainAt = now
                let temps = (0..<ntc).compactMap { i -> Int? in
                    let raw = Int(be16(d,23+2*i))
                    return raw == 0 || raw == 65535 ? nil : Int((Double(raw-2731)/10).rounded())
                }
                latest = Reading(voltage: Double(be16(d,0))/100, current: Double(Int16(bitPattern:be16(d,2)))/100,
                    remaining: Double(be16(d,4))/100, capacity: Double(be16(d,6))/100,
                    soc: Int(d[19]), cycles: Int(be16(d,8)), cellCount:n, temperatures:temps, mos:d[20],
                    protection:be16(d,16), balance:UInt32(be16(d,12)) << 16 | UInt32(be16(d,14)),
                    firmware:"\(d[18] >> 4).\(d[18] & 15)", cells:cells)
                pending = nil; next = 4; nextAt = now
            } else {
                guard count/2 == cellCount, now-mainAt <= 5 else { continue }
                let raw = stride(from:0,to:count,by:2).map { be16(d,$0) }
                cells = raw.allSatisfy { (500...6000).contains($0) } ? raw.map { Double($0)/1000 } : []
                auxiliaryAt = now; pending = nil; next = 3; nextAt = max(now+0.3,mainAt+1)
                // DD04 cannot refresh pack telemetry; cells accompany the next valid DD03.
            }
        }
        return latest
    }

    private func be16(_ bytes: [UInt8], _ i: Int) -> UInt16 { UInt16(bytes[i]) << 8 | UInt16(bytes[i+1]) }
}
