#!/usr/bin/env python3
# Billie Chat X for Mac: lets the app scale the rich text composer's font (it hard-codes the system body
# font, 13 pt on the Mac, so the composer shrank when formatting was turned on). Run on the generated
# matrix-rich-text-editor-swift package folder; safe to run twice.
import pathlib, sys

root = pathlib.Path(sys.argv[1]) / "Sources"
font_file = root / "HTMLParser" / "WysiwygFont.swift"
font_file.write_text('''import Synchronization
import UIKit

/// The composer's body font: the system body font times `scale`, which the app sets (Billie Chat X).
public nonisolated enum WysiwygFont {
    private static let scaleStorage = Mutex<CGFloat>(1)

    public static var scale: CGFloat {
        get { scaleStorage.withLock { $0 } }
        set { scaleStorage.withLock { $0 = newValue } }
    }

    public static var body: UIFont {
        let font = UIFont.preferredFont(forTextStyle: .body)
        return font.withSize((font.pointSize * scale).rounded())
    }
}
''')

old = "UIFont.preferredFont(forTextStyle: .body)"
for rel in ["HTMLParser/HTMLParser.swift",
            "WysiwygComposer/Components/WysiwygComposerView/WysiwygComposerViewModel.swift",
            "WysiwygComposer/Components/WysiwygComposerView/WysiwygComposerView.swift"]:
    path = root / rel
    text = path.read_text()
    if old not in text and "WysiwygFont.body" not in text:
        sys.exit(f"font call not found in {rel}: update patch-rich-text-font.py")
    text = text.replace(old, "WysiwygFont.body")
    if "WysiwygComposer/" in rel and "import HTMLParser" not in text:
        text = text.replace("import SwiftUI", "import HTMLParser\nimport SwiftUI", 1)
    path.write_text(text)
print("rich text composer font hook added")
