import SwiftUI

struct ContractPanelView: View {
    var body: some View { Text("合约") }
}
struct PositionCardView: View {
    var position: ContractPosition
    var body: some View { Text(position.symbol) }
}
struct ContractOrderRow: View {
    var order: ContractOrder
    var body: some View { Text(order.symbol) }
}
struct TransferView: View {
    var body: some View { Text("划转") }
}
