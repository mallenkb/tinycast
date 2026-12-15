import Foundation

@main
struct NetworkProcessTest {
    static let header = ",bytes_in,bytes_out,rtt_avg,rtt_var,\n"

    static func owner(_ pid: Int32, _ name: String) -> NetworkProcesses.Owner {
        if pid == 10 || pid == 11 { return .init(name: "Browser", path: "/Applications/Browser.app") }
        return .init(name: name, path: nil)
    }

    static func main() {
        var stream = NetworkProcessStream()
        func receive(_ rows: String, at time: TimeInterval) -> NetworkProcesses? {
            stream.consume(Data(rows.utf8), at: time, owner: owner)
        }

        precondition(receive(",bytes_", at: 0) == nil)
        precondition(receive("in,bytes_out,rtt_avg,rtt_var,\nMain.10,1", at: 0) == nil)
        let preview = receive("00,200,,,\nHelper.11,5", at: 0.005)
        precondition(preview?.entries.count == 1 && preview?.entries.first?.traffic == nil)
        let rest = receive("0,75,,,\nTool, CLI.20,20,70,,,\n", at: 0.01)
        precondition(rest?.entries.map(\.id.name) == ["Browser", "Tool, CLI"])

        let rates = receive(
            header + "Main.10,200,250,,,\nHelper.11,100,125,,,\nTool, CLI.20,0,80,,,\n"
                + "New.30,9000,400,,,\ntcp4 socket,1,2,12 ms,4 ms,\nudp6 socket,1,2,,,\n", at: 2)
        precondition(rates?.entries.count == 2, "Publish rates before another header arrives")
        precondition(rates?.entries.first?.traffic == NetworkTraffic(received: 75, sent: 50))
        precondition(rates?.entries.last?.traffic == NetworkTraffic(received: 0, sent: 5))
        precondition(rates?.latency == 12 && rates?.jitter == 4)

        let idle = receive(header + "Main.10,200,250,,,\n", at: 3)
        precondition(idle?.entries.isEmpty == true, "Clear idle rows promptly")
        let burst = header + "Main.10,210,250,,,\n" + header + "Main.10,230,250,,,\n"
        precondition(receive(burst, at: 5) == nil, "Avoid rates from simultaneous headers")
        let next = receive(header + "Main.10,234,251,,,\n", at: 6)
        precondition(next?.entries.first?.traffic == NetworkTraffic(received: 4, sent: 1))
    }
}
