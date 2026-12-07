import Testing
@testable import ZmistCore

struct SpokenPartTests {
    @Test func bothPartsAreSplitAtTheMarkerLine() {
        let parts = SpokenPart.split("Живлення від мережі 12 В.\nSAY: Схема живиться від дванадцяти вольт.")
        #expect(parts.main == "Живлення від мережі 12 В.")
        #expect(parts.spoken == "Схема живиться від дванадцяти вольт.")
    }

    @Test(arguments: ["Живлення 12 В.\nS", "Живлення 12 В.\nSA", "Живлення 12 В.\nSAY", "Живлення 12 В.\n**SA", "Живлення 12 В.\n  *"])
    func aMarkerCutAtAChunkBorderIsHeldBack(_ text: String) {
        let parts = SpokenPart.split(text)
        #expect(parts.main == "Живлення 12 В.")
        #expect(parts.spoken == nil)
    }

    @Test func aMarkerWithNothingAfterItYetShowsNoSecondPart() {
        let parts = SpokenPart.split("Живлення 12 В.\nSAY:")
        #expect(parts.main == "Живлення 12 В.")
        #expect(parts.spoken == nil)
    }

    @Test(arguments: ["Write an ESSAY: about power.", "Він сказав SAY: так.", "Перший рядок.\nESSAY: другий."])
    func theMarkerInsideAWordOrMidLineDoesNotSplit(_ text: String) {
        let parts = SpokenPart.split(text)
        #expect(parts.main == text)
        #expect(parts.spoken == nil)
    }

    @Test(arguments: ["Живлення 12 В.\n**SAY:** Дванадцять вольт.", "Живлення 12 В.\n**SAY: Дванадцять вольт.**",
                      "Живлення 12 В.\n  SAY:   Дванадцять вольт.  "])
    func boldAndSpacesAroundTheMarkerAreDropped(_ text: String) {
        let parts = SpokenPart.split(text)
        #expect(parts.main == "Живлення 12 В.")
        #expect(parts.spoken == "Дванадцять вольт.")
    }

    @Test func boldInsideTheFirstPartIsKept() {
        let parts = SpokenPart.split("Відповідь: **12 В**\n**SAY:** Дванадцять.")
        #expect(parts.main == "Відповідь: **12 В**")
        #expect(parts.spoken == "Дванадцять.")
    }

    @Test func withoutAMarkerTheWholeTextIsTheFirstPart() {
        let text = "Живлення 12 В.\nДругий рядок."
        #expect(SpokenPart.split(text) == (main: text, spoken: nil))
    }
}

struct VisibleAnswerTextTests {
    @Test func finishedTagsAreDroppedAndAHalfWrittenOneIsCut() {
        #expect(PageTagParser.visibleText("Дванадцять вольт. ⟦f1:2⟧⟦f1:") == "Дванадцять вольт.")
        #expect(PageTagParser.visibleText("Дванадцять ⟦f1:2⟧\nSAY: Так.") == "Дванадцять \nSAY: Так.")
    }
}
