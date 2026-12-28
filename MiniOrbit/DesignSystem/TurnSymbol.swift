extension Turn {
    var symbol: String {
        switch self {
        case .straight: "arrow.up"
        case .slightLeft: "arrow.up.left"
        case .left: "arrow.turn.up.left"
        case .slightRight: "arrow.up.right"
        case .right: "arrow.turn.up.right"
        case .uTurn: "arrow.uturn.down"
        case .arrive: "flag.checkered"
        }
    }
}
