import Foundation

/// Errors surfaced by the networking layer, already mapped to something the UI can explain.
public enum NetworkError: Error, Equatable, Sendable {
    case offline
    case timeout
    case server(status: Int)
    case client(status: Int)
    case untrustedServer
    case decoding(String)
    case cancelled
    case transport(code: Int)

    /// Errors worth retrying automatically.
    public var isTransient: Bool {
        switch self {
        case .timeout, .transport: true
        case .server(let status): status >= 500 || status == 429
        case .offline, .client, .untrustedServer, .decoding, .cancelled: false
        }
    }

    /// Message for the user.
    public var userMessage: String {
        switch self {
        case .offline: "Нет подключения к интернету"
        case .timeout: "Биржа долго не отвечает. Попробуйте ещё раз"
        case .server: "Сервер биржи временно недоступен"
        case .client: "Не удалось получить данные"
        case .untrustedServer: "Не удалось проверить сертификат сервера. Соединение прервано ради безопасности"
        case .decoding: "Биржа прислала данные в неожиданном формате"
        case .cancelled: "Запрос отменён"
        case .transport: "Ошибка сети. Попробуйте ещё раз"
        }
    }

    /// Maps URLSession / Foundation errors.
    public static func from(_ error: Error) -> NetworkError {
        if let networkError = error as? NetworkError { return networkError }
        if error is CancellationError { return .cancelled }
        if error is DecodingError { return .decoding(String(describing: error)) }
        guard let urlError = error as? URLError else { return .transport(code: -1) }
        switch urlError.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff:
            return .offline
        case .timedOut: return .timeout
        case .cancelled: return .cancelled
        case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid,
             .serverCertificateHasUnknownRoot, .secureConnectionFailed, .clientCertificateRejected:
            return .untrustedServer
        default: return .transport(code: urlError.errorCode)
        }
    }
}
