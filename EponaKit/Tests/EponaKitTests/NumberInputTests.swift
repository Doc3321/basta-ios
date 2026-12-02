import Foundation
import Testing
@testable import EponaKit

/// Number fields on a right-to-left phone (founder report 2026-12-02): what is typed is kept and
/// every parser reads it.
@Suite("NumberInput: digits typed on an RTL phone")
struct NumberInputTests {
    @Test func asciiDigitsStayAsTyped() {
        #expect(NumberInput.typed("120.5") == "120.5")
        #expect(NumberInput.typed("+972 50-123-4567") == "+972 50-123-4567")
        #expect(NumberInput.typed("") == "")
    }

    @Test func directionMarksAreDropped() {
        #expect(NumberInput.typed("\u{200F}120\u{200E}") == "120")
        #expect(NumberInput.typed("\u{2066}45\u{2069}") == "45")
        #expect(NumberInput.typed("\u{202B}7\u{202C}\u{061C}") == "7")
        #expect(NumberInput.typed("\u{FEFF}9\u{200B}") == "9")
    }

    @Test func arabicIndicAndPersianDigitsBecomeAscii() {
        #expect(NumberInput.typed("\u{0661}\u{0662}\u{0663}") == "123")
        #expect(NumberInput.typed("\u{06F4}\u{06F5}\u{06F6}") == "456")
        #expect(NumberInput.typed("\u{0661}\u{0662}\u{066B}\u{0665}") == "12.5")
    }

    @Test func hebrewLettersAndSeparatorsAreNotTouched() {
        #expect(NumberInput.typed("₪1,250.90") == "₪1,250.90")
        #expect(NumberInput.typed("שלום 5") == "שלום 5")
    }

    @Test func moneyReadsWhatAnRtlKeyboardSends() {
        #expect(Money.parse("\u{200F}120\u{200E}") == 12000)
        #expect(Money.parse("\u{2067}12.5\u{2069}") == 1250)
        #expect(Money.parse("\u{0661}\u{0662}\u{0660}") == 12000)
        #expect(Money.parse("\u{0661}\u{0662}\u{066B}\u{0665}") == 1250)
        #expect(Money.parse("1,250.90") == 125090)
    }

    @Test func codesAndPhonesReadWhatAnRtlKeyboardSends() {
        #expect(AuthInput.code("\u{200F}123 456") == "123456")
        #expect(AuthInput.code("\u{0661}\u{0662}\u{0663}\u{0664}\u{0665}\u{0666}") == "123456")
        #expect(AuthInput.phone("\u{200E}+972 50-123-4567") == "+972501234567")
        #expect(AuthInput.phone("\u{0660}\u{0665}\u{0660}1234567") == "0501234567")
    }

    @Test func saleEditAmountsReadWhatAnRtlKeyboardSends() {
        #expect(SaleEditLogic.amountAgorot("\u{200F}₪ 1,200") == SaleEditLogic.amountAgorot("₪ 1,200"))
        #expect(SaleEditLogic.priceAgorot("\u{200F}12,5") == SaleEditLogic.priceAgorot("12,5"))
    }
}
