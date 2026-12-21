import Foundation
import Combine
import CoreKit
import Persistence

/// "Add / edit position" form logic.
@MainActor
public final class PositionFormViewModel {
    public enum Mode: Equatable {
        case add(Instrument, suggestedPrice: Double?)
        case edit(Position)
    }

    public struct State: Equatable {
        public var title: String
        public var subtitle: String
        public var quantityText: String
        public var priceText: String
        public var totalText: String
        public var issue: String?
        public var canSave: Bool
        public var canDelete: Bool
        public var saveTitle: String
    }

    @Published public private(set) var state: State
    public var onFinish: (() -> Void)?

    private let mode: Mode
    private let portfolio: PortfolioStore
    private let lotSize: Int
    private var showsIssues = false

    public init(mode: Mode, portfolio: PortfolioStore) {
        self.mode = mode
        self.portfolio = portfolio
        switch mode {
        case let .add(instrument, price):
            lotSize = instrument.lotSize
            state = State(
                title: instrument.shortName,
                subtitle: "\(instrument.secid) · лот \(instrument.lotSize) шт.",
                quantityText: String(instrument.lotSize),
                priceText: price.map { Self.editableText(Decimal(price: $0)) } ?? "",
                totalText: "", issue: nil, canSave: false, canDelete: false, saveTitle: "Добавить"
            )
        case .edit(let position):
            lotSize = position.lotSize ?? 1
            state = State(
                title: position.shortName,
                subtitle: "\(position.secid) · редактирование позиции",
                quantityText: Self.editableText(position.quantity),
                priceText: Self.editableText(position.averagePrice),
                totalText: "", issue: nil, canSave: false, canDelete: true, saveTitle: "Сохранить"
            )
        }
        validate()
    }

    /// "273,54" — the format the decimal keypad produces.
    static func editableText(_ value: Decimal) -> String {
        value.formatted(.number.locale(Locale(identifier: "ru_RU")).grouping(.never).precision(.fractionLength(0...6)))
    }

    public func setQuantity(_ text: String) {
        state.quantityText = text
        validate()
    }

    public func setPrice(_ text: String) {
        state.priceText = text
        validate()
    }

    /// Returns false (and reveals the problem) when the input is invalid.
    @discardableResult
    public func save() -> Bool {
        showsIssues = true
        guard case .success(let (quantity, price)) = validate() else { return false }
        switch mode {
        case let .add(instrument, _):
            portfolio.add(Position(
                secid: instrument.secid, board: instrument.board, shortName: instrument.shortName,
                quantity: quantity, averagePrice: price, lotSize: instrument.lotSize
            ))
        case .edit(var position):
            position.quantity = quantity
            position.averagePrice = price
            portfolio.update(position)
        }
        onFinish?()
        return true
    }

    public func delete() {
        guard case .edit(let position) = mode else { return }
        portfolio.remove(id: position.id)
        onFinish?()
    }

    @discardableResult
    private func validate() -> Result<(Decimal, Decimal), PositionInput.Issue> {
        let result = PositionInput.validate(quantity: state.quantityText, price: state.priceText, lotSize: lotSize)
        switch result {
        case .success(let (quantity, price)):
            state.totalText = "Сумма: \(Format.money(quantity * price))"
            state.issue = nil
            state.canSave = true
        case .failure(let issue):
            state.totalText = " "
            // Don't scold while the user is still typing an empty field — only after a save attempt.
            let isEmptyField = issue == .quantityMissing || issue == .priceMissing
            state.issue = showsIssues || !isEmptyField ? issue.message : nil
            state.canSave = false
        }
        return result
    }
}
