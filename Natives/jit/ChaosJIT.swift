// Liga o JIT sem outro app: junta o StikJIT (MPL-2.0) com funcoes que o resto do app, em Objective-C, sabe chamar.
// Compilado por ferramentas/faz_jit.sh em libchaosjit.dylib. Textos devolvidos: libere com free().
import Foundation
@_implementationOnly import idevice

/// Roda no ajudante. Fica parado ate o JIT ligar e o jogo soltar o depurador. Devolve o erro, ou nulo.
@_cdecl("chaos_jit_enable")
public func chaosJITEnable(pid: Int32, pairing: UnsafePointer<CChar>, cache: UnsafePointer<CChar>,
                           script: UnsafePointer<CChar>, force: Int32) -> UnsafeMutablePointer<CChar>? {
    do {
        try StikJIT.enableJIT(targetPID: pid,
                              pairingFile: URL(fileURLWithPath: String(cString: pairing)),
                              ddiPaths: .default(in: URL(fileURLWithPath: String(cString: cache))),
                              script: .customBase64(String(cString: script)),
                              forceScript: force != 0,
                              preparationProgress: { NSLog("[ChaosJIT] %@", String(describing: $0)) },
                              progress: { NSLog("[ChaosJIT] %@", $0) })
        return nil
    } catch {
        return strdup(error.localizedDescription)
    }
}

private let pairingLock = NSLock()
private var pairingCanceled = false

@_cdecl("chaos_jit_pair_cancel")
public func chaosJITPairCancel() {
    pairingLock.lock(); pairingCanceled = true; pairingLock.unlock()
}

private func isCanceled() -> Bool {
    pairingLock.lock(); defer { pairingLock.unlock() }
    return pairingCanceled
}

/// iOS 27: o app se anuncia como um computador e o proprio iPhone pareia com ele, pelos Ajustes.
/// Fica parado ate terminar; chame fora da thread principal. Devolve o erro, "" se foi cancelado, ou nulo.
@_cdecl("chaos_jit_pair")
public func chaosJITPair(name: UnsafePointer<CChar>, out: UnsafePointer<CChar>,
                         pin: @escaping @convention(c) (UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void)
    -> UnsafeMutablePointer<CChar>? {
    pairingLock.lock(); pairingCanceled = false; pairingLock.unlock()

    var host: OpaquePointer?
    var id: UnsafeMutablePointer<CChar>?
    var txt: UnsafeMutablePointer<UInt8>?
    var txtLength: UInt = 0
    if let error = pairable_host_prepare(name, nil, false, &host, &id, &txt, &txtLength, nil) {
        return strdup(IdeviceFFI.consume(error, fallback: "pairing").localizedDescription)
    }
    defer {
        pairable_host_free(host)
        idevice_string_free(id)
        idevice_data_free(txt, txtLength)
    }
    guard let host, let id, let txt,
          let plist = try? PropertyListSerialization.propertyList(
              from: Data(bytes: txt, count: Int(txtLength)), format: nil) as? [String: Any] else {
        return strdup("pairing: no service data")
    }
    let record = plist.compactMapValues { value -> Data? in
        (value as? Data) ?? (value as? String)?.data(using: .utf8) ?? "\(value)".data(using: .utf8)
    }

    // Uma porta qualquer, em IPv6 e IPv4
    let listener = socket(AF_INET6, SOCK_STREAM, 0)
    guard listener >= 0 else { return strdup("socket: \(errno)") }
    defer { close(listener) }
    var off: Int32 = 0
    setsockopt(listener, IPPROTO_IPV6, IPV6_V6ONLY, &off, socklen_t(MemoryLayout<Int32>.size))
    var address = sockaddr_in6()
    address.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
    address.sin6_family = sa_family_t(AF_INET6)
    var length = socklen_t(MemoryLayout<sockaddr_in6>.size)
    let ready = withUnsafeMutablePointer(to: &address) {
        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            bind(listener, $0, length) == 0 && listen(listener, 4) == 0 && getsockname(listener, $0, &length) == 0
        }
    }
    guard ready else { return strdup("listen: \(errno)") }

    var service: NetService?
    DispatchQueue.main.sync {
        service = NetService(domain: "local.", type: "_remotepairing-pairable-host._tcp.",
                             name: String(cString: id), port: Int32(UInt16(bigEndian: address.sin6_port)))
        service?.setTXTRecord(NetService.data(fromTXTRecord: record))
        service?.publish()
    }
    defer { DispatchQueue.main.async { service?.stop() } }

    var last = "pairing: nobody connected"
    while !isCanceled() {
        var wait = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
        guard poll(&wait, 1, 300) > 0 else { continue }
        let peer = accept(listener, nil, nil)
        guard peer >= 0 else { continue }
        defer { close(peer) }
        // se cancelarem no meio, fechar a conexao solta quem esta esperando
        let watch = DispatchSource.makeTimerSource(queue: .global())
        watch.schedule(deadline: .now() + 0.3, repeating: 0.3)
        watch.setEventHandler { if isCanceled() { shutdown(peer, SHUT_RDWR) } }
        watch.resume()
        defer { watch.cancel() }

        var file: OpaquePointer?
        if let error = pairable_host_accept_fd(host, peer, pin, nil, nil, &file) {
            last = IdeviceFFI.consume(error, fallback: "pairing").localizedDescription
            NSLog("[ChaosJIT] %@", last)
            return isCanceled() ? strdup("") : strdup(last)
        }
        defer { rp_pairing_file_free(file) }
        if let error = rp_pairing_file_write(file, out) {
            return strdup(IdeviceFFI.consume(error, fallback: "pairing file").localizedDescription)
        }
        return nil
    }
    return strdup("")
}

/// O arquivo escolhido serve? Devolve 1 se sim.
@_cdecl("chaos_jit_pairing_ok")
public func chaosJITPairingOK(path: UnsafePointer<CChar>) -> Int32 {
    var file: OpaquePointer?
    if let error = rp_pairing_file_read(path, &file) {
        idevice_error_free(error)
        return 0
    }
    rp_pairing_file_free(file)
    return 1
}
