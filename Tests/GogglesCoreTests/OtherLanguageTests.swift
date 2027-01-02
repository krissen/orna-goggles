import CoreGraphics
import XCTest
@testable import GogglesCore

/// Pages as Vision read them in screenshots and recordings of the game in each language: the left edge, middle height from the
/// top, and width of each line, in thousandths of the screen.
final class OtherLanguageTests: XCTestCase {
    private func page(_ text: String) -> [(box: CGRect, text: String)] {
        text.split(separator: "\n").map { line in
            let parts = line.split(separator: " ", maxSplits: 3), (x, y, width) = (Double(parts[0])!, Double(parts[1])!, Double(parts[2])!)
            return (CGRect(x: x / 1000, y: 1 - y / 1000 - 0.008, width: width / 1000, height: 0.016), String(parts[3]))
        }
    }

    private static let german = """
        32 94 345 Legendary Lyncus' Ring
        28 115 178 Inventar
        294 261 411 Legendary Lyncus' Ring
        396 285 149 Exotisch
        423 317 153 Gesperrt
        472 349 63 * 8
        48 390 899 Verlorener Ring des Lynkos, des verwandelten Königs von
        171 411 658 Annwn. Er erhöht viele Eurer Statuswerte.
        66 451 272 STATUSWERTE
        123 479 478 LP: 144 (+144) Mana: 144 (+144)
        620 479 228 Ang: 144 (+124)
        130 505 715 Mag: 144 (+124) Ver: 144 (+124) Wid: 144 (+124)
        70 531 839 Ges: 90 (+ 70) Schutzschild: 0% (-1) Vorausschau: 0 (-10)
        66 581 162 DETAILS
        221 611 450 Ausrüstungsplatz Accessoire
        319 646 374 Erlangt am 2025-11-13
        234 677 459 Verwendbar von Alle Klassen
        123 743 326 APPRAISER'S LOUPE
        649 743 228 UMBENENNEN
        130 802 263 TO ENTSPERREN
        608 802 307 INS LAGER SENDEN
        """
    private static let japanese = """
        28 94 292 Superior Carl's Ring
        32 113 168 P1F4
        326 261 346 Superior Carl's Ring
        285 314 76 ‡†û·
        399 315 313 Ť₴1JW : 56.O/100
        464 350 75 * 10
        35 388 924 ENKE FD5F-ZE
        456 480 73 Eho
        66 524 177 75-77
        114 551 237 HP : 225 (+225)
        148 576 213 ВЕЛ : 81 (+61)
        146 603 234 xa : 24 (+4)
        373 551 263 7†: 225 (+225)
        382 577 213 P500 : 41 (+21)
        399 602 215 PAEE : 2% (+1)
        649 551 212 IX : 81 (+61)
        613 577 213 ВІЛ: 41 (+21)
        630 603 199 FA : O (-10)
        66 652 162 DETAILS
        392 716 329 M1FE 2025-08-06
        630 850 212 - 0"244
        209 908 155 AE^Z
        """
    private static let spanish = """
        31 94 253 Báculo de Acólito
        28 115 215 Inventario
        350 259 296 Báculo de Acólito
        465 286 73 * 10
        120 324 757 Un báculo anudado de un seguidor de Mammon.
        66 365 218 ATRIBUTOS
        265 392 442 Ata: 0 (-288) Mag: 242 (-46)
        66 441 161 DETAILS
        246 472 344 Emplazamiento Arma
        338 506 369 Adquirido 2027-01-02
        340 539 288 Categoría Báculos
        280 573 512 Utilizable por Usuarios de magia
        328 607 164 Materiales
        560 607 83 Plata
        558 633 107 Runita
        558 658 121 Madera
        114 725 347 LUPA DE VALORADOR
        622 725 227 •O BLOQUEAR
        92 783 388 MARCAR COMO BASURA
        580 783 360 MANDAR AL ALMACÉN
        211 873 98 TIRAR
        615 873 237 DESMANTELAR
        """
    private static let spanishWithAdornments = """
        32 95 514 Godforged Angelic Arisen Qatvanga
        28 115 215 Inventario
        549 240 79 ...
        192 262 609 Godforged Angelic Arisen Qatvanga
        435 279 124 Nivel 13
        407 309 184 Bloqueado
        464 344 73 * 10
        72 383 852 Archibáculo de Mammon, el demonio de la arrogancia.
        66 421 219 ATRIBUTOS
        92 448 256 Maná: 918 (+918)
        347 448 533 Ata: 166 (-122) Mag: 1 822 (+1 534)
        158 475 659 Def: 99 (+99) Res: 99 (+99) Des: 140 (+140)
        88 501 798 Guardia: 169% (+169) Previsión: 7 (+7) Crít: 23% (+23)
        410 527 155 Dos manos
        426 557 142 SAGRADO
        69 610 151 ABILITY
        381 639 234 Desesperanza
        126 666 744 Inflige gran daño arcano a todos los oponentes.
        69 717 192 ADORNOS
        158 753 691 • Legendary Blackened Eye of Kerberos
        69 784 858 Ojo cristalizado de Kerberos. Cuando se engarza, puede
        161 811 676 otorgar a un arma propiedades adicionales.
        151 837 669 Ata: 16 Mag: 16 Def: 16 Res: 16 Guardia: 2%
        403 862 166 Previsión: 7
        293 907 148 Legenda
        92 938 353 Una reliquia de Mamm
        564 906 198 in Teardrop
        558 938 348 • cuando se engarza es
        """
    private static let korean = """
        508 310 22 8
        120 416 489 *3: -175 (-175) 04: -175 (-175)
        161 443 442 118: 246(-779) 27:0 (-132)
        628 416 224 401: 164 (-861)
        622 442 186 *18: 0% (- 4)
        66 491 161 DETAILS
        432 556 275 2= 2027-01-02
        503 619 82 ·|CH: 5
        562 712 148 ONE NE
        """
    private static let italianLabelsAsInEnglish = """
        32 95 391 Alabarda del Naga Fregiato
        28 115 215 Inventario
        265 262 467 Alabarda del Naga Fregiato
        164 324 672 Grezza arma di un guerriero Naga Fregiato.
        66 364 230 STATISTICHE
        271 392 429 Att: 201 (-87) Mag: 0 (-288)
        66 441 161 DETAILS
        340 471 251 Categoria Arma
        347 505 360 Ottenuto 2027-01-02
        340 538 364 Categoria Armi ad asta
        271 571 372 Utilizzabile da Guerrieri
        350 606 183 Materiali r
        538 607 108 • Ferro
        508 634 130 # Osso
        555 662 102 Legno
        123 724 325 APPRAISER'S LOUPE
        644 725 180 •° BLOCCA
        161 783 252 CIANFRUSAGLIA
        653 783 214 AL DEPOSITO
        196 873 129 SCARTA
        637 873 192 SMANTELLA
        """

    func testKnowsAnItemInEachLanguageSeen() {
        for (name, text) in [("German", Self.german), ("Japanese", Self.japanese), ("Spanish", Self.spanish), ("Spanish, adorned", Self.spanishWithAdornments),
                             ("Korean", Self.korean), ("Italian", Self.italianLabelsAsInEnglish)] {
            XCTAssertTrue(OtherLanguage.isItem(page(text)), name)
        }
    }

    /// An item picked up before the language was changed keeps its name, and the page is in English all the same.
    func testAPageInEnglishIsNotTold() {
        let english = Self.italianLabelsAsInEnglish.replacing("Inventario", with: "Inventory").replacing("STATISTICHE", with: "STATS")
            .replacing("Categoria Arma", with: "Equip place Weapon").replacing("Ottenuto", with: "Acquired").replacing("Utilizzabile da", with: "Useable by")
        XCTAssertFalse(OtherLanguage.isItem(page(english)))
        // Any one of its words is enough, for the others may be misread or under a notice.
        for word in ["Inventory", "STATS", "STATS-", "Equip place Weapon", "Acquired 2027-01-02", "Useable by All classes", "Inventery"] {
            XCTAssertFalse(OtherLanguage.isItem(page(Self.german + "\n100 700 200 " + word)), word)
        }
    }

    func testNeedsTheWholeForm() {
        let german = page(Self.german)
        XCTAssertFalse(OtherLanguage.isItem(german.filter { $0.text != "DETAILS" }), "no heading under the stats")
        XCTAssertFalse(OtherLanguage.isItem(german.filter { !$0.text.contains("(") }), "no stats")
        // Scrolled, the English words would be out of view too.
        XCTAssertFalse(OtherLanguage.isItem(german.map { ($0.box.offsetBy(dx: 0, dy: 0.35), $0.text) }))
        XCTAssertFalse(OtherLanguage.isItem([]))
    }

    func testIsToldOnceAndAtTheSecondLook() {
        var teller = OtherLanguageTeller()
        let start = Date(timeIntervalSince1970: 1_000_000)
        func look(_ other: Bool, english: Bool = false, _ at: Double) -> Bool { teller.tells(other: other, english: english, seen: start + at) }
        XCTAssertFalse(look(true, 0))
        XCTAssertTrue(teller.doubtful)
        XCTAssertFalse(look(false, 1), "the page went away")
        XCTAssertFalse(teller.doubtful)
        XCTAssertFalse(look(true, 2))
        XCTAssertTrue(look(true, 3))
        for at in 4...9 { XCTAssertFalse(look(true, Double(at)), "once a capture") }
        XCTAssertFalse(teller.doubtful)
    }

    func testIsNotToldRightAfterAPageInEnglish() {
        var teller = OtherLanguageTeller()
        let start = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertFalse(teller.tells(other: false, english: true, seen: start))
        for at in [-5.0, 1, 2, 19] { XCTAssertFalse(teller.tells(other: true, english: false, seen: start + at)) }
        XCTAssertFalse(teller.doubtful)
        XCTAssertFalse(teller.tells(other: true, english: false, seen: start + 21))
        XCTAssertTrue(teller.tells(other: true, english: false, seen: start + 22))
    }

    func testFitsANotification() {
        XCTAssertLessThanOrEqual(OtherLanguage.detail.count, 255)
        XCTAssertLessThanOrEqual(Announcer.foreignName.detail.count, 255)
    }

    /// The names are of the test's own catalog, since the real one is not in the repository. Together they have every English letter.
    func testANameWithOtherLettersIsForeign() {
        let catalog = Catalog(items: ["Mochi’s Sweetroll", "Quick Brown Fox", "Jumps Over the Lazy Dog"].map { CatalogItem(id: $0, name: $0, stats: [:], boss: 0) })
        for name in ["Túnica de Acólito", "Меч Маммона", "슈페리어", "Superior Schädel"] { XCTAssertTrue(catalog.isForeign(name), name) }
        for name in ["Mochi’s Sweetroll", "Mochi's Sweetroll", "Godforged Angelic Arisen Qatvanga", "Bag of Tricks (2)", "Scudo di Macha"] {
            XCTAssertFalse(catalog.isForeign(name), name)
        }
        XCTAssertFalse(Catalog(items: []).isForeign("Túnica de Acólito"), "nothing is known without a catalog")
    }

    func testNoNameOfTheCatalogIsForeign() throws {
        try XCTSkipIf(Catalog.bundled.items.isEmpty, "no catalog: run tools/import_yaco.py")
        for item in Catalog.bundled.items { XCTAssertFalse(Catalog.bundled.isForeign(item.name), item.name) }
        for name in ["Túnica de Acólito", "Superior Schädel"] { XCTAssertTrue(Catalog.bundled.isForeign(name), name) }
    }
}
