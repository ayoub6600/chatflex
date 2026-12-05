import UIKit

/// «شارك لـ ChatFlex»: saves what was shared into the App Group and opens ChatFlex, which picks it up
/// (receive_sharing_intent on the Dart side, lib/src/features/share/shared_inbox.dart).
class ShareViewController: RSIShareViewController {
    override func shouldAutoRedirect() -> Bool {
        return true
    }
}
