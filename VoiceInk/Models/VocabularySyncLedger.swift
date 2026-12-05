import Foundation
import SwiftData

// Only standalone Agent Flow configures this model. The private ledger and the
// vocabulary it describes commit in the same SwiftData store transaction.
@Model
final class VocabularySyncLedger {
    var data: Data

    init(data: Data) { self.data = data }
}
