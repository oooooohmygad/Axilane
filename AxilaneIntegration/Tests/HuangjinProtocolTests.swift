import Foundation

@main
struct HuangjinProtocolTests {
    static func data(_ hex: String) -> Data {
        let chars = Array(hex)
        return Data(stride(from:0,to:chars.count,by:2).map { UInt8(String(chars[$0...$0+1]),radix:16)! })
    }
    static func main() {
        precondition(AxilaneHuangjinDiscovery.matchesName(" 03hj123 "))
        precondition(AxilaneHuangjinDiscovery.matchesName("hjeb-01"))
        precondition(AxilaneHuangjinDiscovery.matchesName("黄金锂电-01"))
        precondition(!AxilaneHuangjinDiscovery.matchesName("JBD-HJEB"))
        precondition(AxilaneHuangjinDiscovery.matchesService("ff04"))
        precondition(AxilaneHuangjinDiscovery.matchesService("0000FF04-0000-1000-8000-00805f9b34fb"))
        precondition(!AxilaneHuangjinDiscovery.matchesService("FF00"))
        precondition(AxilaneHuangjinDiscovery.isCompatibleNotifyError(NSError(domain: "CBATTErrorDomain", code: 10)))
        precondition(!AxilaneHuangjinDiscovery.isCompatibleNotifyError(NSError(domain: "CBATTErrorDomain", code: 3)))
        precondition(!AxilaneHuangjinDiscovery.isCompatibleNotifyError(nil))
        let p = HuangjinProtocol()
        precondition(p.nextRequest(now:0) == HuangjinProtocol.basicRequest)
        let main = data("DD03002D1F320000176517700014348800000000000033640318030B980B8B0B970000001770176500BB00001800000040F90977")
        precondition(p.append(main.prefix(20),now:0.062) == nil)
        precondition(p.append(main.dropFirst(20).prefix(20),now:0.062) == nil)
        let r = p.append(main.dropFirst(40),now:0.062)!
        precondition(abs(r.voltage-79.86)<0.001 && abs(r.remaining-59.89)<0.001 && r.soc==100 && r.cellCount==24)
        precondition(p.nextRequest(now:1) == HuangjinProtocol.cellsRequest)
        let cells = data("DD0400300CF80CF90CF80CF80CF90CF90CF90CF90CF90CF90CF80CFA0CF90CF90CFA0CF90CF90CF90CF90CFA0CF90CF90CF90CFAE75877")
        precondition(p.append(cells.prefix(20),now:1.1)==nil)
        precondition(p.append(cells.dropFirst(20),now:1.2)==nil)
        precondition(p.nextRequest(now:2)==HuangjinProtocol.basicRequest)
        let next=p.append(main,now:2.1)!
        precondition(next.cells.count==24 && abs(next.cells[0]-3.32)<0.001)
        let bad=HuangjinProtocol(); _=bad.nextRequest(now:0)
        var damaged=main; damaged[damaged.count-2] ^= 1
        precondition(bad.append(damaged,now:0.1)==nil)
        precondition(bad.nextRequest(now:4)==nil && bad.halted)
        precondition(!HuangjinProtocol.permits(data("DD5A0300FFFD77")))
        precondition(!HuangjinProtocol.permits(data("DDA50500FFFB77")))
        print("Huangjin captured DD03/DD04, fragmentation, checksum, freshness and read-only tests passed")
    }
}
