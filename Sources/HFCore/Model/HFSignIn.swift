import Foundation

/// What the hub made of the token `login` handed it: whom it signs in and what it may do, or why it was refused.
public enum HFSignIn: Sendable, Equatable {
    /// The CLI keeps the login now. `access` is the hub's word for the token: `read`, `write` or `fineGrained`.
    case signedIn(user: String, access: String?)
    /// The hub would not take the token (invalid, revoked, an organization's): its words, the token withheld.
    case refused(String)
}
