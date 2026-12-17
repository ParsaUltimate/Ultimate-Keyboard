// Putting the Spotlight panel's field right when it differs from what the typist wrote.
enum PanelRepair {
    static func edit(field: [Character], model: [Character]) -> (deleteCount: Int, text: String) {
        var p = 0
        while p < field.count && p < model.count && field[p] == model[p] { p += 1 }
        return (field.count - p, String(model[p...]))
    }
}
