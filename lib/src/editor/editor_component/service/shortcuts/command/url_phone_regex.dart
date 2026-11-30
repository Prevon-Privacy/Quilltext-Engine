// The phone regex shared by the paste-time and the save-time linkifier.
// Web addresses are found by `auto_link.dart` (`findLinkSpans`).
//
// `kPhoneRegex` IS anchored at both ends (^...$), so `hasMatch(paragraph)`
// only fires when the ENTIRE paragraph is a phone string: a phone number in
// the middle of prose is far more likely a false positive than a deliberate
// link.

/// Matches a phone-number string (anchored start+end).
///
///   `^\+?(?:[0-9][\s-.]?)+[0-9]$`
final RegExp kPhoneRegex = RegExp(r'^\+?(?:[0-9][\s-.]?)+[0-9]$');
