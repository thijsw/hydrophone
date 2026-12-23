import Testing
@testable import Hydrophone

/// Encoding/quality label shown on track rows and the Now Playing hero.
struct QualityLabelTests {
    @Test func losslessShowsFormatName() {
        #expect(Song(id: "1", title: "T", bitRate: 1024, suffix: "flac").qualityLabel == "FLAC")
        #expect(Song(id: "1", title: "T", bitRate: 1411, suffix: "wav").qualityLabel == "WAV")
        #expect(Song(id: "1", title: "T", suffix: "aif").qualityLabel == "AIFF")
    }

    @Test func lossyShowsBitRate() {
        #expect(Song(id: "1", title: "T", bitRate: 320, suffix: "mp3").qualityLabel == "320 kbps")
        #expect(Song(id: "1", title: "T", bitRate: 256, suffix: "m4a").qualityLabel == "256 kbps")
    }

    @Test func fallsBackToSuffixThenNil() {
        #expect(Song(id: "1", title: "T", suffix: "ogg").qualityLabel == "OGG")
        #expect(Song(id: "1", title: "T").qualityLabel == nil)
    }

    @Test func losslessRanksAboveAnyLossyBitRate() {
        let flac = Song(id: "1", title: "T", bitRate: 700, suffix: "flac")
        let mp3 = Song(id: "2", title: "T", bitRate: 320, suffix: "mp3")
        #expect(flac.qualityRank > mp3.qualityRank)
    }

    @Test func resolutionIsForLosslessFiles() {
        let redBook = Song(id: "1", title: "T", suffix: "flac", bitDepth: 16, samplingRate: 44_100)
        #expect(redBook.resolutionLabel == "16/44.1")
        #expect(!redBook.isHiRes)
        #expect(redBook.formatLabel == "FLAC")
        let hiRes = Song(id: "2", title: "T", suffix: "flac", bitDepth: 24, samplingRate: 96_000)
        #expect(hiRes.isHiRes)
        #expect(hiRes.formatLabel == "24/96")
        let mp3 = Song(id: "3", title: "T", bitRate: 320, suffix: "mp3", bitDepth: 0, samplingRate: 44_100)
        #expect(mp3.resolutionLabel == nil)
        #expect(mp3.formatLabel == "320 kbps")
    }

    @Test func anM4AWithABitDepthIsALAC() {
        #expect(Song(id: "1", title: "T", bitRate: 900, suffix: "m4a", bitDepth: 16).qualityLabel == "ALAC")
    }

    @Test func coverLettersSkipArticles() {
        #expect(GlyphCover.letters(of: "The Köln Concert") == "Kö")
        #expect(GlyphCover.letters(of: "’Round About Midnight") == "Ro")
        #expect(GlyphCover.letters(of: "A") == "A")
        #expect(GlyphCover.letters(of: "…") == "?")
    }
}
