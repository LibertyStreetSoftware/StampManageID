import Foundation
import ImageIO
import UIKit

@main struct VerifyCatalog {
    static func main() async throws {
        func match(_ stamp: StampIdentification, front: Data? = nil) -> StampIdentification {
            StampCatalog.resolve([stamp], front: front)[0]
        }
        // Confidence describes only the number being displayed. The same
        // evidence can imply different ratings after a manual selection.
        do {
            var stamp = StampIdentification(country: "Australia", scottNumber: " #955 ? ", michelNumber: "912")
            func row() -> StampFieldRow? { stamp.fieldRows.first { $0.label == "Scott # (Est.)" } }
            func assessment() -> ScottConfidence? { row()?.confidence }
            precondition(row()?.value == "955" && stamp.scottNumber == " #955 ? ")
            precondition(assessment()?.level == .low && assessment()?.reason == .insufficient)
            precondition(stamp.fieldRows.filter { $0.confidence != nil }.count == 1)
            let air = ScottMatch.Candidate(number: "955", description: "Air conservation", year: "1985",
                                           denomination: "50c", perforation: "14 x 13")
            let other = ScottMatch.Candidate(number: "955a", description: "Other printing", year: "1985",
                                             denomination: "50c", perforation: "13")
            stamp.scottNumber = "955"
            stamp.scottMatch = ScottMatch(originalNumber: "955", recommendedNumber: "955", candidates: [air], visualNumber: "955")
            precondition(assessment()?.level == .high && assessment()?.listing == air)
            stamp.scottMatch?.isPhotoOverride = true
            precondition(assessment()?.level == .moderate && assessment()?.reason == .photoOnly)
            stamp.scottMatch?.isPhotoOverride = false
            stamp.scottNumber = "955a"
            precondition(assessment()?.level == .low && assessment()?.reason == .differentPhoto("955"))
            stamp.scottNumber = "955"
            stamp.scottMatch?.uncertainMarkingNumber = "955"
            precondition(assessment()?.reason == .uncertainMarking && assessment()?.level == .low)
            stamp.scottMatch?.uncertainMarkingNumber = "954"
            precondition(assessment()?.level == .high)
            stamp.scottMatch?.uncertainMarkingNumber = nil
            stamp.scottMatch?.visualNumber = nil
            precondition(assessment()?.level == .moderate && assessment()?.reason == .catalogOnly)
            stamp.scottMatch = ScottMatch(originalNumber: "955", recommendedNumber: nil, candidates: [air], visualNumber: "955")
            precondition(assessment()?.level == .moderate && assessment()?.reason == .photoOnly)
            stamp.scottMatch?.visualNumber = nil
            precondition(assessment()?.reason == .possible)
            stamp.scottMatch = ScottMatch(originalNumber: "955", recommendedNumber: "955", candidates: [air, other],
                                           visualNumber: "955a", needsPerforationCheck: true)
            precondition(assessment()?.level == .moderate && assessment()?.reason == .checkPerforations)
            stamp.scottMatch?.needsPerforationCheck = false
            stamp.scottMatch?.needsVarietyCheck = true
            precondition(assessment()?.level == .moderate && assessment()?.reason == .checkPrinting)
            stamp.scottMatch = ScottMatch(originalNumber: "955", recommendedNumber: "955", candidates: [air, other], visualNumber: "955")
            precondition(assessment()?.level == .moderate && assessment()?.reason == .similarIssue("955a"))
            let later = ScottMatch.Candidate(number: "1234", description: air.description, year: "1991", denomination: "50c", perforation: air.perforation)
            stamp.scottMatch = ScottMatch(originalNumber: "955", recommendedNumber: "955", candidates: [air, later], visualNumber: "955")
            precondition(assessment()?.reason == .similarIssue("1234"))
            stamp.scottMatch?.visualNumber = "955a"
            precondition(assessment()?.reason == .differentPhoto("955a"))
            stamp.scottMatch = ScottMatch(originalNumber: "954", recommendedNumber: "955", candidates: [air],
                                           visualNumber: "955", hasDenominationConflict: true)
            precondition(assessment()?.level == .high)
            stamp.scottNumber = "954"
            precondition(assessment()?.level == .low && assessment()?.reason == .valueConflict)
            stamp.scottMatch?.visualNumber = nil
            stamp.scottNumber = "955A"
            precondition(assessment()?.reason == .differentRecommendation("955"))
            for empty: String? in [nil, "", "  ", " ? ", "#?"] {
                stamp.scottNumber = empty
                precondition(row() == nil)
            }
            precondition(ScottConfidence.clean("  #2LJ5? ") == "2LJ5")
            precondition(ScottConfidence.clean("C9a") != ScottConfidence.clean("C9A"))
            print("Scott confidence checks passed")
        }
        // The model called the scene "Journey to Bethlehem", while the
        // catalog calls it "Flight Into Egypt". The stamp shows a bare 95.
        do {
            let scan = StampIdentification(isBackOfBook: false, stampCategory: "General Issues",
                country: "Canada", scottNumber: "1877", denomination: "95 cents", year: "2000",
                designSubject: "Journey to Bethlehem", format: "Single", perforation: "13.3",
                textOnStamp: "CANADA 95 CHRISTMAS NOËL 2000", shortDesc: "Canada Christmas 2000 Journey to Bethlehem")
            var result = match(scan)
            let evidence = result.scottMatch!
            precondition(evidence.originalNumber == "1877" && evidence.hasDenominationConflict)
            precondition(evidence.separateOriginalNumber == "1877")
            precondition(evidence.recommendedNumber == nil && evidence.visualNumber == nil)
            precondition(result.scottNumber == "1875")
            precondition(result.fieldRows.compactMap(\.confidence).first?.level == .moderate)

            // Re-evaluating suggestions must not undo a collector's manual selection.
            result.scottNumber = evidence.originalNumber
            precondition(result.fieldRows.compactMap(\.confidence).first?.reason == .valueConflict)
            let refreshed = await StampCatalog.suggestions(for: result)
            precondition(refreshed?.originalNumber == "1877" && result.scottNumber == "1877")
            let saved = try JSONDecoder().decode(StampIdentification.self, from: JSONEncoder().encode(result))
            precondition(saved.scottNumber == "1877")

            let item = evidence.candidates.first { $0.number == "1875" }!
            let duplicate = ScottMatch(originalNumber: " #1875? ", recommendedNumber: nil, candidates: [item])
            precondition(duplicate.separateOriginalNumber == nil && duplicate.strongerCandidate == nil)
            let rival = ScottMatch.Candidate(number: "1817", description: "Christmas 1999 - Angel with candle",
                                             year: "1999", denomination: "95c", perforation: "13.4x13.4")
            var choices = ScottMatch(originalNumber: "1877", recommendedNumber: nil, candidates: [rival, item])
            precondition(choices.strongerCandidate == nil) // equal support, no arbitrary first choice
            choices.visualNumber = "1875"
            precondition(choices.strongerCandidate == item)
            precondition(ScottConfidence(number: item.number, match: choices)?.reason == .photoOnly)
            choices.needsVarietyCheck = true
            precondition(choices.strongerCandidate == nil)
            print("Scott default selection checks passed")
        }
        let possum = StampIdentification(isBackOfBook: false, stampCategory: "General Issues",
            country: "Australia", scottNumber: "983", denomination: "50 cents", year: "1984",
            designSubject: "Leadbeater's Possum", format: "Single", perforation: "14 x 13.5",
            textOnStamp: "Australia 50c / Leadbeater's Possum / Endangered Species")
        do {
            let morocco = StampCatalog.britishMorocco, forces = StampCatalog.eastAfricaForces
            for (authority, predecimal, scan, catalog) in [
                ("Solomon Islands", true, "$1 on 10/-", "$1 on 10sh"),
                ("German Offices in Morocco", false, "10 Céntimos on 10 Pfennige", "10c on 10pf"),
                ("Panama", false, "1 centésimo on 5 centésimos de Balboa", "1c on 5c"),
                ("Papua New Guinea", true, "5d on ½d", "5p on 1/2p"),
                ("Cook Islands", true, "2d (Rua Pene)", "2p"),
                ("Antigua", true, "1/2d (Half Penny)", "0.5p"),
                (morocco, true, "40 céntimos (on 4d)", "40c on 4p"),
                (morocco, true, "15 Centimos on 1 1/2 Pence", "15c on 1½p"),
                (morocco, true, "5 Centimes on 1/2 Penny", "5c on ½ p"),
                (morocco, true, "2/6 (2 Shillings 6 Pence)", "2sh6p"),
                (morocco, true, "45 Pesetas on £1", "45pe on £1"),
                (forces, true, "15 cents (on 1½d)", "15c on 1½ p"),
                (forces, true, "2 1/2d", "2½ p"),
                ("Peru", false, "95 Intis (surcharged on 300 Soles)", "95i over 300s"),
                ("Peru", false, "250,000 Intis", "250000i"),
                ("Albania", false, "3 Francs (Fr. Ar)", "3fr"),
                ("Albania", false, "3 Fr.ar", "3fr"),
                ("Falkland Islands", false, "10p on 2/-", "10p on 2sh"),
                ("Falkland Islands", false, "15p on 3/- (3 shillings)", "15p on 3sh"),
                ("Falkland Islands", false, "15p on 3s", "15p on 3sh"),
                ("Falkland Islands", false, "7½p on 1s6d", "7½p on 1sh6p")
            ] {
                let observed = StampCatalog.denomination(scan, issuer: authority, oldPence: predecimal)
                let listed = StampCatalog.catalogDenomination(catalog, issuer: authority, oldPence: predecimal)
                precondition(observed == listed, "\(scan) normalized to \(observed), expected \(listed)")
            }
            precondition(StampCatalog.denomination("2d (Toru Pene)", issuer: "Cook Islands", oldPence: true) != "2d")
            precondition(StampCatalog.denomination("2d (Rua Pene)", issuer: "Cook Islands", oldPence: false) != "2d")
            precondition(StampCatalog.denomination("1 centésimo on 5 centésimos de Balboa", issuer: "Italy", oldPence: false) != "1c on 5c")
            precondition(StampCatalog.denomination("10 Centimos on 10 Pfennig", issuer: "Germany", oldPence: false) != "10c on 10pf")
            for (issuer, reading, different) in [
                ("Peru", "95 intis on 300 soles", "95 soles on 300 intis"),
                ("Peru", "95 intis", "95i over 300s"),
                ("Falkland Islands", "10p on 2/-", "10p on 2p"),
                ("Falkland Islands", "10p on 2/- (3 shillings)", "10p on 2sh"),
                ("Falkland Islands", "10p on 2/6", "10p on 2sh"),
                ("Falkland Islands", "15p on 3/-", "15p"),
                ("Falkland Islands", "1/2", "1sh2p"),
                ("Albania", "3 Francs (Fr.Ar)", "3f")
            ] {
                precondition(StampCatalog.denomination(reading, issuer: issuer, oldPence: false)
                    != StampCatalog.catalogDenomination(different, issuer: issuer, oldPence: false), reading)
            }
            var issue = StampIdentification(country: morocco, denomination: "15c on 1½d",
                                             textOnStamp: "15 CÉNTIMOS")
            precondition(StampCatalog.moroccoCurrency(issue)?.accepts("69") == true)
            precondition(StampCatalog.moroccoCurrency(issue)?.accepts("424") == false)
            issue.textOnStamp = "15 CENTIMES"
            precondition(StampCatalog.moroccoCurrency(issue)?.accepts("69") == false)
            precondition(StampCatalog.moroccoCurrency(issue)?.accepts("424") == true)
            issue.denomination = "15 centimos on 1½d"
            precondition(StampCatalog.moroccoCurrency(issue)?.accepts("69") == false)
            precondition(StampCatalog.moroccoCurrency(issue)?.accepts("424") == false)
            issue.denomination = "15c on 1½d"
            issue.textOnStamp = "MOROCCO AGENCIES"
            precondition(StampCatalog.moroccoCurrency(issue) == nil)
        }

        // The two administrations share prices. An indistinct or conflicting
        // overprint must not move an ordinary Somali stamp to a British issue.
        do {
            var issue = StampIdentification(isBackOfBook: true, stampCategory: "Occupation",
                country: "Somalia", scottNumber: "N13", denomination: "20 cents on 2 pence",
                year: "1948", designSubject: "King George VI", format: "Single",
                variety: "20 cents surcharge on Great Britain",
                textOnStamp: "POSTAGE REVENUE B. M. A. SOMALIA 20 CENTS 2D")
            let military = match(issue)
            precondition(military.country == StampCatalog.eastAfricaForces && military.scottNumber == "12")
            precondition(military.scottMatch?.visualNumber == nil)
            issue.year = "1950"
            issue.textOnStamp = "B.A. SOMALIA 2D POSTAGE REVENUE 20 CENTS"
            precondition(match(issue).scottNumber == "23")
            for bad in ["SOMALIA 20 CENTS 2D", "B.M.A. SOMALIA POSTAGE M.E.F. 20 CENTS 2D",
                        "B.M.A. SOMALIA E.A.F. POSTAGE 20 CENTS 2D", "B.A. SOMALIA POSTAGE 20 CENTS",
                        "B.A. SOMALIA POSTAGE REVENUE 25 CENTS 2D"] {
                issue.textOnStamp = bad
                precondition(match(issue).country == "Somalia" && match(issue).scottNumber == "N13", bad)
            }
            issue = StampIdentification(isBackOfBook: false, stampCategory: "General Issues",
                country: "Great Britain (Morocco Agencies)", scottNumber: "73",
                denomination: "15 Centimos on 1½d", year: "1935", designSubject: "George V Silver Jubilee",
                format: "Single", textOnStamp: "SILVER JUBILEE MOROCCO AGENCIES 1½D POSTAGE 15 CENTIMOS")
            precondition(match(issue).scottNumber == "69")
            issue.textOnStamp = "SILVER JUBILEE MOROCCO AGENCIES 1½D POSTAGE 15 CENTIMES"
            precondition(match(issue).scottNumber == "73") // conflicting currency fields
            issue.denomination = "15 Centimes on 1½d"
            precondition(match(issue).scottNumber == "424")
            issue.textOnStamp = "SILVER JUBILEE TANGIER MOROCCO AGENCIES 1½D POSTAGE 15 CENTIMES"
            precondition(match(issue).scottNumber == "73")
        }

        // Optional second pass with the developer's catalog photos and the
        // shipping visual index. No user images are needed in the repository.
        if CommandLine.arguments.count == 3 {
            let root = URL(fileURLWithPath: CommandLine.arguments[2])
            func image(_ file: String) throws -> Data {
                try Data(contentsOf: root.appendingPathComponent(file + ".jpg"))
            }
            do {
                var issue = StampIdentification(isBackOfBook: false, stampCategory: "General Issues",
                    country: "British Solomon Islands", scottNumber: "162", denomination: "$1 on 10/-",
                    year: "1966", designSubject: "White Cockatoo", format: "Single",
                    variety: "Decimal currency surcharge", textOnStamp: "BRITISH SOLOMON ISLANDS / WHITE COCKATOO / $1 / 10/-")
                let bird = try image("182/165")
                precondition(match(issue, front: bird).scottMatch?.candidates.contains { $0.number == "165" } == true)
                issue.scottNumber = "165"
                let birdVariety = try image("182/165a")
                precondition(match(issue, front: birdVariety).fieldRows.compactMap(\.confidence).first?.level == .low)
                issue.textOnStamp = "NEW ZEALAND $1"
                precondition(match(issue, front: bird).scottMatch == nil)
                issue = StampIdentification(isBackOfBook: false, stampCategory: "General Issues",
                    country: "Great Britain (Offices in Tangier)", scottNumber: "533", denomination: "5d",
                    year: "1949", color: "Brown", designSubject: "King George VI", format: "Single",
                    variety: "TANGIER overprint", textOnStamp: "POSTAGE REVENUE TANGIER 5D")
                let tangier = try image("796/535")
                precondition(match(issue, front: tangier).scottMatch?.candidates.contains { $0.number == "535" } == true)
                precondition(match(issue, front: tangier).scottNumber == "535")
                let otherValue = try image("796/533")
                precondition(match(issue, front: otherValue).scottNumber != "535")
                issue.textOnStamp = "POSTAGE REVENUE TANGIER 3D"
                precondition(match(issue, front: tangier).scottNumber != "535")
                issue.textOnStamp = "POSTAGE REVENUE 5D"
                precondition(match(issue, front: tangier).scottMatch == nil)
            }

            do {
                let numeral = StampIdentification(isBackOfBook: false, stampCategory: "Occupation", country: "Germany",
                    scottNumber: "614", denomination: "75 Pfennig", year: "1948", color: "Blue",
                    designSubject: "Numeral 75 with posthorn overprint", format: "Single", perforation: "14",
                    variety: "Netzaufdruck (Network Posthorn Overprint)", textOnStamp: "DEUTSCHE POST 75 PFENNIG")
                for scan in [try image("532/592"), try image("532/553")] {
                    precondition(match(numeral, front: scan).scottNumber != "598")
                }
                var harvest = StampIdentification(isBackOfBook: true, stampCategory: "Occupation", country: "Hungary",
                    scottNumber: "1N15", denomination: "2 fillér", year: "1919", color: "Brown-orange",
                    designSubject: "Harvesters", format: "Single", perforation: "15",
                    variety: "Double overprint: diagonal KÖZTÁRSASÁG plus 1919 Baranya occupation overprint",
                    textOnStamp: "2 FILLÉR 2 MAGYAR KIR. POSTA KÖZTÁRSASÁG 1919 Baranya")
                precondition(StampVisualMatcher.Service.recognized(harvest) == .baranya)
                let both = try image("7/7N38")
                precondition(match(harvest, front: both).scottNumber == "7N38")
                for scan in [try image("7/7N7"), try image("7/7N8"), try image("7/7N41")] {
                    let conflict = match(harvest, front: scan)
                    precondition(conflict.scottNumber != "7N38")
                    precondition(conflict.fieldRows.compactMap(\.confidence).first?.level != .high)
                }
                harvest.variety += " possibly inverted"
                precondition(StampVisualMatcher.Service.recognized(harvest) == nil)
                harvest.variety = "Double overprint: Baranya"
                precondition(StampVisualMatcher.Service.recognized(harvest) == nil)
            }

            // A different war tax overprint should not validate a text-only guess.
            do {
                let tax = StampIdentification(isBackOfBook: true, stampCategory: "War Tax", country: "Antigua",
                    scottNumber: "MR1", denomination: "1/2d (Half Penny)", year: "1916", color: "Green",
                    designSubject: "Seal of the Colony", format: "Single", variety: "Black WAR STAMP overprint",
                    textOnStamp: "ANTIGUA POSTAGE REVENUE HALF PENNY WAR STAMP")
                let other = try image("379/MR2")
                precondition(match(tax, front: other).fieldRows.compactMap(\.confidence).first?.level == .low)
            }

            // A postal tax surcharge can retain the original air post legend.
            do {
                var tax = StampIdentification(isBackOfBook: true, stampCategory: "Air Post Postal Tax", country: "Panama",
                    scottNumber: "RAC1", denomination: "1 centésimo on 5 centésimos de Balboa", year: "1940",
                    color: "Red and Black", designSubject: "Presidents Arosemena and Roosevelt", format: "Single",
                    perforation: "12.5", variety: "1 centésimo surcharge and anti-cancer overprint",
                    textOnStamp: "PANAMÁ CORREO AÉREO LUCHA CONTRA EL CANCER 1 CENTÉSIMO CINCO CENTÉSIMOS DE BALBOA")
                let taxPhoto = try image("744/RA28")
                let answer = match(tax, front: taxPhoto)
                precondition(answer.scottNumber == "RA28" && answer.scottMatch?.isPhotoOverride == true)
                precondition(answer.fieldRows.compactMap(\.confidence).first?.level == .moderate)
                for scan in [try image("744/C101"), try image("744/RA29")] {
                    precondition(match(tax, front: scan).scottNumber != "RA28")
                }
                let legend = tax.textOnStamp
                for token in ["CINCO", "EL CANCER", "AÉREO", "1 CENTÉSIMO"] {
                    tax.textOnStamp = legend.replacingOccurrences(of: token, with: "")
                    precondition(match(tax, front: taxPhoto).scottNumber != "RA28", token)
                }
                tax.textOnStamp = legend + " 20"
                precondition(match(tax, front: taxPhoto).scottNumber != "RA28")
            }

            // Air post surcharges need both prices in the lettering and a
            // compatible image. A similar design alone can be a different issue.
            do {
                var pesos = StampIdentification(isBackOfBook: true, stampCategory: "Air Post", country: "Argentina",
                    scottNumber: "C76", denomination: "5.60 Pesos on 5 Pesos", year: "1960",
                    color: "Brown with green surcharge", designSubject: "Tierra del Fuego oil derricks, sheep, and forest",
                    format: "Single", perforation: "13.5", variety: "5.60 Pesos on 5 Pesos Air Post surcharge",
                    textOnStamp: "ARGENTINA CORREOS 5 PESOS TIERRA DEL FUEGO RIQUEZA AUSTRAL AEREO 5 60 PESOS")
                let brown = try image("382/C82"), green = try image("382/C83")
                let corrected = match(pesos, front: brown)
                precondition(corrected.scottNumber == "C82" && corrected.scottMatch?.isPhotoOverride == true)
                precondition(corrected.fieldRows.compactMap(\.confidence).first?.level == .moderate)
                precondition(match(pesos, front: green).scottNumber != "C82")
                let legend = pesos.textOnStamp
                for replacement in ["", "5 6", "5 06", "5/60", "5-60", "18", "5 60 9"] {
                    pesos.textOnStamp = legend.replacingOccurrences(of: "5 60", with: replacement)
                    precondition(match(pesos, front: brown).scottNumber != "C82", replacement)
                }
                pesos.textOnStamp = legend.replacingOccurrences(of: "5 PESOS", with: "3 PESOS")
                precondition(match(pesos, front: brown).scottNumber != "C82")
            }
            do {
                var redCross = StampIdentification(isBackOfBook: true, stampCategory: "Air Post", country: "Guatemala",
                    scottNumber: "C296", denomination: "13c on 3c", year: "1964", color: "Dark Brown, Blue, and Red",
                    designSubject: "Pedro de Bethancourt tending a patient with Red Cross emblem",
                    format: "Single", perforation: "14", variety: "Surcharged 13c on 3c",
                    textOnStamp: "CORREOS DE GUATEMALA·C·A· AEREO HABILITADA 13c.—1964 PEDRO DE BETHANCOURT CONMEMORATIVAS DE LA·CRUZ ROJA 3 CTS STAATSDRUCKEREI WIEN")
                let marked = try image("883/C289"), base = try image("883/C221")
                let corrected = match(redCross, front: marked)
                precondition(corrected.scottNumber == "C289" && corrected.scottMatch?.isPhotoOverride == true)
                precondition(corrected.fieldRows.compactMap(\.confidence).first?.level == .moderate)
                precondition(match(redCross, front: base).scottNumber != "C289")
                let legend = redCross.textOnStamp
                for (token, replacement) in [("13c", "9c"), ("3 CTS", ""), ("3 CTS", "2 CTS"), ("1964", "1965")] {
                    redCross.textOnStamp = legend.replacingOccurrences(of: token, with: replacement)
                    precondition(match(redCross, front: marked).scottNumber != "C289", token)
                }
                redCross.textOnStamp = legend
                redCross.color = "Dark Brown, Green, and Red"
                precondition(match(redCross, front: marked).scottNumber != "C289")
            }

            // The same flower, original shilling stamp and 6p reissue have
            // different numbers. Do not infer a surcharge from the flower alone.
            do {
                let marked = try image("494/205"), plain = try image("494/218")
                let base = try image("494/174")
                precondition(StampInk.hasValueBar(in: marked))
                precondition(!StampInk.hasValueBar(in: plain) && !StampInk.hasValueBar(in: base))
                precondition(!StampInk.hasValueBar(in: Data()))
                var flower = StampIdentification(isBackOfBook: false, stampCategory: "General Issues",
                    country: "Falkland Islands", scottNumber: "218", denomination: "6p", year: "1972",
                    color: "Multicolored", designSubject: "Scurvy Grass", format: "Single", perforation: "14",
                    textOnStamp: "Oxalis enneaphylla Scurvy Grass 6p Falkland Islands")
                let corrected = match(flower, front: marked)
                precondition(corrected.scottNumber == "205" && corrected.scottMatch?.isPhotoOverride == true)
                precondition(corrected.fieldRows.compactMap(\.confidence).first?.level == .moderate)
                precondition(match(flower, front: plain).scottNumber == "218")
                precondition(match(flower, front: base).scottNumber != "205")
                precondition(StampCatalog.resolve([flower], front: marked, useVisual: false)[0].scottNumber != "205")
                precondition(StampCatalog.resolve([flower], front: marked, hasReverse: true)[0].scottNumber != "205")
                flower.variety = "Possible inverted surcharge"
                precondition(match(flower, front: marked).scottNumber != "205")
                flower.variety = ""
                flower.format = "Block"
                precondition(match(flower, front: marked).scottNumber != "205")
            }
            // A strong contradictory photo must survive the currency and
            // occupation filters even if the transcription is otherwise exact.
            do {
                let jubilee = StampIdentification(isBackOfBook: false, stampCategory: "General Issues",
                    country: "Morocco Agencies", scottNumber: "73", denomination: "15 Centimos on 1½d",
                    year: "1935", designSubject: "George V Silver Jubilee", format: "Single",
                    textOnStamp: "SILVER JUBILEE MOROCCO AGENCIES 1½D POSTAGE 15 CENTIMOS")
                let spanish = match(jubilee, front: try image("796/69"))
                let french = match(jubilee, front: try image("796/424"))
                precondition(spanish.scottNumber == "69" && spanish.scottMatch?.visualNumber == "69")
                precondition(french.scottNumber != "69" && french.fieldRows.compactMap(\.confidence).first?.level == .low)
                let military = StampIdentification(isBackOfBook: false, stampCategory: "Occupation",
                    country: "Somalia", scottNumber: "11", denomination: "20 cents on 2d", year: "1948",
                    format: "Single", textOnStamp: "POSTAGE REVENUE B.M.A. SOMALIA 20 CENTS 2D")
                let admin = match(military, front: try image("478/12"))
                let later = match(military, front: try image("478/23"))
                precondition(admin.scottNumber == "12" && admin.country == StampCatalog.eastAfricaForces)
                precondition(later.scottNumber != "12" && later.fieldRows.compactMap(\.confidence).first?.level == .low)
            }

            // Reuse the front-only search made during the network request. The
            // result must also agree when computed synchronously for an edit.
            let conservation = StampIdentification(isBackOfBook: false, stampCategory: "Commemorative", country: "Australia",
                scottNumber: "955", denomination: "50c", year: "1985", designSubject: "Cloud hanging from a clothesline",
                format: "Single", textOnStamp: "50c PRECIOUS PURE AIR Australia", shortDesc: "1985 Australia Precious Pure Air Conservation")
            let airFront = root.appendingPathComponent("394/955.jpg")
            var stored = conservation
            stored.isBackOfBook = nil
            let rating = await StampCatalog.savedConfidence(for: stored, original: conservation, frontURL: airFront)
            precondition(rating?.level == .high && rating?.number == "955")
            stored.scottNumber = "954"
            let changed = await StampCatalog.savedConfidence(for: stored, original: conservation, frontURL: airFront)
            precondition(changed?.level == .low && stored.scottNumber == "954")
            print("Saved Scott confidence checks passed")
            let lizard = try image("691/O68B")
            guard let index = StampVisualIndex.bundled,
                  let search = StampVisualMatcher.Search(front: lizard),
                  let best = search.hits.first else { preconditionFailure("Missing front search") }
            precondition(best.distance == 0 && search.hits.count <= 640)
            precondition(search.linesByKey.count == search.hits.count)
            precondition(zip(search.hits, search.hits.dropFirst()).allSatisfy {
                ($0.distance, $0.vision, $0.key) <= ($1.distance, $1.vision, $1.key)
            })
            // Check both approximated retrieval and exact finalist scoring.
            for hit in search.hits.prefix(5) {
                guard let pair = index.fingerprints(for: hit.key) else { preconditionFailure() }
                precondition(hit.vision == Int((search.vision ^ pair.vision).nonzeroBitCount.wrappedSum()))
                let expected = search.windows.map { Int(($0 ^ pair.lines).nonzeroBitCount.wrappedSum()) }.min()
                precondition(hit.lines == expected)
            }
            let nz = StampIdentification(isBackOfBook: true, stampCategory: "Official", country: "New Zealand",
                scottNumber: "O69", denomination: "8d", year: "1938", color: "Chocolate",
                designSubject: "Tuatara lizard", format: "Single", perforation: "14 x 13.5",
                variety: "Official overprint", textOnStamp: "NEW ZEALAND Official TUATARA 8D POSTAGE & REVENUE 8D")
            let found = StampCatalog.resolve([nz], front: lizard, prepared: search)[0]
            precondition(found.scottNumber == "O68B" && found.scottMatch?.hasDenominationConflict == true)
            precondition(found.scottMatch == match(nz, front: lizard).scottMatch)
            precondition(StampCatalog.resolve([nz], front: lizard, useVisual: false, prepared: search)[0].scottNumber == "O69")
            precondition(StampCatalog.resolve([nz], front: lizard, hasReverse: true, prepared: search)[0].scottNumber == "O69")
            precondition(StampCatalog.resolve([nz, nz], front: lizard, prepared: search).allSatisfy { $0.scottNumber == "O69" })
            var unclear = nz
            unclear.textOnStamp = "NEW ZEALAND TUATARA 8D"
            precondition(StampCatalog.resolve([unclear], front: lizard, prepared: search)[0].scottNumber == "O69")
            unclear = nz
            unclear.scottNumber = "O84" // Same face value as the photo.
            precondition(StampCatalog.resolve([unclear], front: lizard, prepared: search)[0].scottNumber == "O84")
            let plane = try image("223/C9a")
            let swiss = StampIdentification(isBackOfBook: true, stampCategory: "Air Post", country: "Switzerland",
                scottNumber: "C8", denomination: "50 centimes", year: "1923", designSubject: "Biplane",
                format: "Single", textOnStamp: "50 HELVETIA 50")
            let paired = StampCatalog.resolve([swiss], front: plane, prepared: search)[0]
            precondition(paired.scottNumber == "C9" && paired.scottMatch?.needsVarietyCheck == true)
            precondition(paired.scottMatch?.visualNumber == "C9a")
            precondition(paired.scottMatch?.candidates.map(\.number) == ["C9", "C9a"])
            var otherAir = swiss
            otherAir.variety = "Overprint in black"
            precondition(match(otherAir, front: plane).scottMatch?.needsVarietyCheck != true)
            otherAir = swiss
            otherAir.textOnStamp = "50 50"
            precondition(match(otherAir, front: plane).scottMatch?.needsVarietyCheck != true)
            otherAir = swiss
            otherAir.country = "Austria"
            precondition(match(otherAir, front: plane).scottMatch?.needsVarietyCheck != true)
            otherAir = swiss
            otherAir.scottNumber = "C9a"
            precondition(match(otherAir, front: plane).scottNumber == "C9a")
            // Exact values and an independently measured overprint can
            // support a correction. Losing the base price must not promote it.
            let portrait = try image("464/183")
            var seven = StampIdentification(isBackOfBook: false, stampCategory: "General Issues",
                country: "Denmark", scottNumber: "181", denomination: "7 øre on 20 øre",
                year: "1926", color: "Red", designSubject: "King Christian X", format: "Single",
                perforation: "14 x 14.5", variety: "7 øre black surcharge on 20 øre red",
                textOnStamp: "DANMARK C X 20 ØRE 7 7")
            precondition(match(seven, front: portrait).scottNumber == "183")
            seven.textOnStamp = "DANMARK C X 7 ØRE"
            precondition(match(seven, front: portrait).scottMatch?.isPhotoOverride != true)
            seven.textOnStamp = "DANMARK C X 20 ØRE 7 7"
            seven.scottNumber = "191" // same price pair, another design
            precondition(match(seven, front: portrait).scottMatch?.isPhotoOverride != true)
            seven.scottNumber = "180"
            seven.denomination = "20 øre"
            seven.color = "Orange"
            seven.variety = "20 øre surcharge"
            seven.textOnStamp = "DANMARK 20 ØRE 20"
            let incomplete = match(seven, front: try image("464/176"))
            precondition(incomplete.scottMatch?.uncertainMarkingNumber == "105")
            print("Printed amounts and photo override checks passed")
            print("Whole-catalog search and service checks passed")
            // The ordinary design must not pass the charity test, and a
            // different color overprint must not pass the Berlin test.
            let tower = try image("464/B14")
            let plainTower = try image("464/288")
            let berlin = try image("532/9N3")
            let alternate = try image("532/9N23")
            let planeStamp = try image("301/C807")
            let serbia = try image("161/2NJ8")
            precondition(StampInk.supports(.redSides, in: tower))
            precondition(!StampInk.supports(.redSides, in: plainTower))
            precondition(StampInk.supports(.darkRising, in: berlin))
            precondition(!StampInk.supports(.darkRising, in: alternate))
            precondition(StampInk.supports(.redLines, in: planeStamp))
            precondition(!StampInk.supports(.redLines, in: tower))
            precondition(StampInk.supports(.darkFalling, in: serbia))
            precondition(!StampInk.supports(.darkFalling, in: berlin))
            do {
                let pair = StampIdentification(isBackOfBook: true, stampCategory: "Air Post", country: "Peru",
                    scottNumber: "C438", denomination: "50.00 Soles on 2.60 Soles", year: "c. 1981", color: "Green and red",
                    designSubject: "Monument to the Indigenous Farmer", format: "Single", perforation: "13.5",
                    variety: "50.00 red surcharge on 2.60 Soles", textOnStamp: "PERU AEREO 50.00 LIMA-1935 S/2.60")
                let air = match(pair, front: try image("757/C454"))
                precondition(air.scottNumber == "C454" && air.scottMatch?.isPhotoOverride == true)
                let different = match(pair, front: try image("757/C434"))
                precondition(different.scottMatch?.isPhotoOverride != true)

                var dated = StampIdentification(isBackOfBook: false, stampCategory: "General Issues", country: "Iceland",
                    scottNumber: "45", denomination: "3 aurar", year: "1902", color: "Orange",
                    designSubject: "Crowned numeral 3", format: "Single", perforation: "12.75",
                    variety: "Black Í GILDI '02–'03 overprint", textOnStamp: "ÍSLAND Í GILDI '02–'03 3 AUR.")
                let front = try image("11/49")
                let choice = match(dated, front: front)
                precondition(choice.scottNumber == "49" && choice.scottMatch?.needsPerforationCheck == true)
                precondition(Set(choice.scottMatch?.candidates.map(\.number) ?? []) == ["49", "63"])
                dated.perforation = "14 x 13.5"
                precondition(match(dated, front: front).scottMatch?.isPhotoOverride != true)
            }
            print("Printed surcharge, inscription and perforation checks passed")
            // A red base is not itself evidence of a red overprint.
            let darkInk = try image("532/9N15"), redInk = try image("532/9N32")
            precondition(StampInk.risingInk(in: darkInk) == .black && StampInk.risingInk(in: redInk) == .red)
            precondition(StampInk.risingInk(in: berlin) == nil && StampInk.risingInk(in: alternate) == nil)
            let ordinary = try image("414/69"), noHyphen = try image("414/69a")
            precondition(!StampInk.confirmsMissingHyphen(ordinary) && StampInk.confirmsMissingHyphen(noHyphen))
            let diagonal = try image("396/425"), vertical = try image("396/429")
            precondition(!StampInk.pairedTriples(in: diagonal) && StampInk.pairedTriples(in: vertical))
            // A very similar frame must not override a conflicting printed price.
            let newPrice = StampIdentification(isBackOfBook: false, stampCategory: "General Issues", country: "Monaco",
                scottNumber: "176", denomination: "2.25 francs", year: "1940", color: "Red with black surcharge",
                designSubject: "Numeral", format: "Single", perforation: "14 x 13.5",
                variety: "POSTES 2f25 surcharge on 2 Francs Recouvrements stamp",
                textOnStamp: "RECOUVREMENTS VALEURS IMPAYEES 2 Fc MONACO POSTES ET TELEGRAPHES POSTES 2f25")
            for other in ["653/142", "653/144"] {
                let rejected = match(newPrice, front: try image(other))
                precondition(rejected.scottMatch?.isPhotoOverride != true)
            }
            print("Ink color, missing hyphen, vertical bars and conflicting surcharge checks passed")
            var commemorative = StampIdentification(isBackOfBook: true, stampCategory: "Air Post", country: "Venezuela",
                scottNumber: "C811", denomination: "2 Bolivares on 1 Bolivar", year: "1962",
                color: "Olive Green with Red Overprint", designSubject: "Caracas post office",
                format: "Single", perforation: "14", variety: "Upata anniversary airmail surcharge",
                textOnStamp: "REPUBLICA DE VENEZUELA BICENTENARIO DE UPATA 1762-1962 RESELLADO AEREO 1,00 BOLIVAR VALOR Bs. 2,00")
            precondition(match(commemorative, front: planeStamp).scottNumber == "C807")
            precondition(StampCatalog.resolve([commemorative], front: planeStamp, useVisual: false)[0].scottNumber == "C811")
            precondition(StampCatalog.resolve([commemorative], front: planeStamp, hasReverse: true)[0].scottNumber == "C811")
            precondition(match(commemorative, front: tower).scottNumber != "C807")
            let plain = commemorative
            commemorative.variety = "Possible inverted Upata anniversary airmail surcharge"
            precondition(match(commemorative, front: planeStamp).scottNumber != "C807")
            commemorative = plain
            commemorative.scottNumber = "C811a"
            precondition(match(commemorative, front: planeStamp).scottNumber == "C811a")
            commemorative = plain
            commemorative.textOnStamp = "REPUBLICA DE VENEZUELA 1762-1962 RESELLADO AEREO 1,00 BOLIVAR VALOR Bs. 2,00"
            precondition(match(commemorative, front: planeStamp).scottNumber != "C807")
            print("Corroborated overprint and surcharge image checks passed")

            // Different catalog perforations of the same design should not
            // split the photo vote. Neither picture establishes an exact gauge.
            for photo in ["394/793", "394/793a"] {
                let data = try image(photo)
                for guess in ["983", "906", "793", "793a", ""] {
                    var item = possum
                    item.scottNumber = guess
                    let result = match(item, front: data)
                    precondition(result.scottNumber == (guess == "793a" ? "793a" : "793"), guess)
                    precondition(result.scottMatch?.needsPerforationCheck == true)
                    precondition(result.scottMatch?.candidates.map(\.number) == ["793", "793a"])
                    precondition(result.scottMatch?.hasDenominationConflict == ["983", "906"].contains(guess))
                    if guess == "793a" { precondition(result.scottMatch?.recommendedNumber == nil) }
                }
            }
            let crocodile = StampIdentification(isBackOfBook: false, stampCategory: "General Issues",
                country: "Australia", scottNumber: "985", denomination: "90c", year: "1986",
                designSubject: "Freshwater Crocodile", format: "Single", perforation: "14.5 x 14",
                textOnStamp: "Freshwater Crocodile 90c AUSTRALIA")
            let reptile = match(crocodile, front: try image("394/799"))
            precondition(reptile.scottNumber == "799" && reptile.scottMatch?.needsPerforationCheck == true)
            precondition(reptile.scottMatch?.candidates.map(\.number) == ["799", "799a"])
            print("Perforation family image checks passed")
            var block = StampIdentification(country: "Canada", scottNumber: "1817a",
                denomination: "46 cents", year: "1999", format: "Block of 4",
                shortDesc: "Canada 1999 Children's Art block of 4")
            let joined = try image("346/1862a")
            let sheet = try image("346/1862b")
            let corrected = match(block, front: joined)
            precondition(corrected.scottNumber == "1862a" && corrected.scottMatch?.visualNumber == "1862a")
            precondition(corrected.scottMatch?.originalNumber == "1817a" && corrected.year == "2000")
            precondition(corrected.shortDesc == "Canada 2000 Children's Art block of 4")
            precondition(match(block, front: sheet).scottMatch?.recommendedNumber == nil)
            block.format = "Souvenir Sheet"
            block.denomination = "4 × 46¢"
            precondition(match(block, front: sheet).scottNumber == "1862b")
            precondition(match(block, front: joined).scottMatch?.recommendedNumber == nil)
            block.format = "Plate Block"
            let other = try image("346/1852a")
            precondition(match(block, front: other).scottNumber == "1852a")
            let single = try image("346/1860")
            precondition(match(block, front: single).scottMatch?.recommendedNumber == nil)
            let american = StampIdentification(country: "United States", denomination: "8c", format: "Block of 4")
            let multiple = try image("347/1443a")
            let ambiguous = match(american, front: multiple)
            precondition(ambiguous.scottNumber == nil)
            precondition(Set(ambiguous.scottMatch?.candidates.map(\.number) ?? []) == ["1443a", "1443e"])
            // Three issuers reuse this airmail design, price pair and year.
            let gabon = try image("524/C3")
            let brazzaville = try image("867/C1")
            let centralAfrica = try image("834/C4")
            let oneWord: [Substring] = ["gabonaise"]
            let twoWords: [Substring] = ["du", "congo"]
            precondition(StampInk.fitsRedInscription(gabon, words: oneWord))
            precondition(StampInk.fitsRedInscription(brazzaville, words: twoWords))
            precondition(!StampInk.fitsRedInscription(gabon, words: twoWords))
            precondition(!StampInk.fitsRedInscription(brazzaville, words: oneWord))
            precondition(!StampInk.fitsRedInscription(centralAfrica, words: twoWords))
            precondition(!StampInk.fitsRedInscription(centralAfrica, words: oneWord))
            precondition(!StampInk.fitsRedInscription(Data(), words: twoWords))
            var air = StampIdentification(isBackOfBook: true, stampCategory: "Air Post",
                country: "Republic of the Congo", scottNumber: "C3", denomination: "250F on 500F", year: "1960",
                format: "Single", perforation: "13", variety: "Red surcharge 250F on 500F",
                textOnStamp: "AFRIQUE ÉQUATORIALE FRANÇAISE / 500F / 250F / OLYMPIADE 1960 / REPUBLIQUE DU CONGO / POSTE AERIENNE")
            precondition(match(air, front: brazzaville).scottNumber == "C1")
            precondition(match(air, front: gabon).scottNumber == "C3")
            precondition(match(air, front: centralAfrica).scottNumber == "C3")
            air.textOnStamp += " 50F"
            precondition(match(air, front: brazzaville).scottNumber == "C3")
            // An unchanged British face value needs a visible territorial overprint.
            let levant = try image("797/49")
            var office = StampIdentification(isBackOfBook: false, stampCategory: "General Issues",
                country: "British Levant", scottNumber: "56", denomination: "3 pence", year: "1921",
                color: "Violet", designSubject: "King George V", format: "Single", perforation: "15 x 14",
                variety: "Overprinted LEVANT", textOnStamp: "3 3 POSTAGE REVENUE THREE PENCE LEVANT")
            precondition(match(office, front: levant).scottNumber == "49")
            office.textOnStamp = "3 3 POSTAGE REVENUE THREE PENCE"
            precondition(match(office, front: levant).scottNumber == "56")
            office.textOnStamp += " LEVANT 10"
            precondition(match(office, front: levant).scottNumber == "56")
            office.textOnStamp = "3 3 POSTAGE REVENUE THREE PENCE LEVANT"
            office.variety = "Possible LEVANT overprint"
            precondition(match(office, front: levant).scottNumber == "56")
            office.variety = "Overprinted LEVANT"
            office.scottNumber = "20" // A competing issue also lists 3 pence.
            precondition(match(office, front: levant).scottNumber == "20")
            let eritrea = try image("490/90")
            var transfer = StampIdentification(isBackOfBook: false, stampCategory: "General Issues",
                country: "Eritrea", scottNumber: "41", denomination: "5 centesimi", year: "1910",
                color: "Green", designSubject: "King Victor Emmanuel III", format: "Single", perforation: "14",
                variety: "ERITREA overprint", textOnStamp: "POSTE ITALIANE 5 CENTESIMI ERITREA")
            precondition(match(transfer, front: eritrea).scottNumber == "90")
            transfer.textOnStamp = "POSTE ITALIANE 5 CENTESIMI"
            precondition(match(transfer, front: eritrea).scottNumber == "41")
            transfer.textOnStamp += " ERITREA"
            transfer.scottNumber = "35"
            precondition(match(transfer, front: eritrea).scottNumber == "35")
            print("Territorial overprint checks passed")
            let gumTapping = try image("214/O56")
            var official = StampIdentification(isBackOfBook: true, stampCategory: "Official",
                country: "Sudan", scottNumber: "O46", denomination: "6 Piastres", year: "1951",
                color: "Black and Blue", designSubject: "Gum Tapping", format: "Single", perforation: "13",
                variety: "S.G. Official Overprint", textOnStamp: "SUDAN / S.G. / GUM TAPPING / 6 PT")
            precondition(match(official, front: gumTapping).scottNumber == "O56")
            official.textOnStamp = "SUDAN / S.G. / 6 PT"
            precondition(match(official, front: gumTapping).scottNumber == "O46")
            official.textOnStamp = "SUDAN / GUM TAPPING / 6 PT"
            precondition(match(official, front: gumTapping).scottNumber == "O46")
            // Same portrait and value, different overprint settings. The Irish
            // inscription alone cannot turn the other printing into a match.
            let rival = try image("27/27")
            let otherSetting = try image("27/48")
            let ireland = StampIdentification(isBackOfBook: false, stampCategory: "General Issues",
                country: "Ireland", scottNumber: "3", denomination: "2½d", year: "1922", color: "Blue",
                designSubject: "King George V", format: "Single", perforation: "15 x 14",
                variety: "Red overprint", textOnStamp: "Rialtas Sealadaċ na hÉireann 1922 / 2½ TWO PENCE HALFPENNY 2½")
            precondition(match(ireland, front: rival).scottNumber != "9")
            precondition(match(ireland, front: otherSetting).scottNumber != "9")

            print("Shared airmail overprint checks passed")
            print("Joined block and sheet checks passed")
            return
        }
        // A literal price must agree with the reported unit and subject.
        do {
            let withheld = match(possum)
            precondition(withheld.scottNumber == nil && withheld.scottMatch?.originalNumber == "983")
            precondition(withheld.scottMatch?.hasDenominationConflict == true)
            var edited = withheld
            edited.scottNumber = "793"
            let originalConflict = await StampCatalog.suggestions(for: edited)
            precondition(originalConflict?.hasDenominationConflict == true && edited.scottNumber == "793")
            edited.textOnStamp = "Australia / Leadbeater's Possum / Endangered Species"
            let revised = await StampCatalog.suggestions(for: edited)
            precondition(revised?.originalNumber == "983" && revised?.hasDenominationConflict == false)
            edited.country = ""
            let unresolved = await StampCatalog.suggestions(for: edited)
            precondition(unresolved == nil)
            precondition(StampCatalog.resolve([possum], front: nil, hasReverse: true)[0].scottNumber == "983")
            var item = possum
            for price in ["50c", "50¢", "50 CENTS", "50 c"] {
                item.textOnStamp = "Australia " + price + " Leadbeater's Possum"
                precondition(StampCatalog.printedSingleValue(item, face: "50c"), price)
            }
            for price in ["1950", "50", "50p", "50 crowns", "$50", "50c?", ".50c", "1.50c", "50½c",
                          "50/100c", "50c on 33c", "50c+10c", "50c 50c", "150c", "0,50c"] {
                item.textOnStamp = "Australia " + price + " Leadbeater's Possum"
                precondition(!StampCatalog.printedSingleValue(item, face: "50c"), price)
            }
            item = possum
            item.variety = "Overprinted in black"
            precondition(!StampCatalog.printedSingleValue(item, face: "50c"))
            item = possum
            item.format = "Block of 4"
            precondition(!StampCatalog.printedSingleValue(item, face: "50c"))
            item = possum
            item.isBackOfBook = true
            precondition(!StampCatalog.printedSingleValue(item, face: "50c"))
            item = possum
            item.scottNumber = "793"
            precondition(match(item).scottNumber == "793")
            item.scottNumber = "793a"
            precondition(match(item).scottNumber == "793a")
        }
        // A foreign office requires both the postal authority and the territory.
        do {
            var british = StampIdentification(country: "British Levant", denomination: "80pa on 5p",
                year: "1887", designSubject: "Queen Victoria", textOnStamp: "POSTAGE REVENUE")
            for name in ["British Levant", "Great Britain (Offices in the Turkish Empire)", "British Post Offices in Turkey"] {
                british.country = name
                let result = match(british)
                precondition(result.country == name && result.scottMatch?.candidates.first?.number == "5")
            }
            for name in ["Levant", "Offices in the Turkish Empire", "British and French Offices in Turkey"] {
                british.country = name
                precondition(match(british).scottMatch == nil)
            }
            var german = StampIdentification(country: "German Offices in the Turkish Empire",
                denomination: "10pa on 5pf", year: "1900", designSubject: "German stamp surcharged",
                textOnStamp: "REICHSPOST")
            precondition(match(german).scottMatch?.candidates.first?.number == "13")
            german.issuerType = "Occupation Authority"
            precondition(match(german).scottMatch == nil)
            german.issuerType = "Foreign Post Office"
            german.textOnStamp += " CHINA"
            precondition(match(german).scottMatch == nil)
            var french = StampIdentification(country: "French Offices in the Ottoman Empire",
                denomination: "3pia on 75c", year: "1885", designSubject: "Peace and Commerce",
                textOnStamp: "REPUBLIQUE FRANCAISE")
            precondition(match(french).scottMatch?.candidates.first?.number == "4")
            for mark in ["CAVALLE", "DEUTSCHES REICH", "VATHY"] {
                french.textOnStamp = mark
                precondition(match(french).scottMatch == nil)
            }
            var bosnia = StampIdentification(country: "Yugoslavia (Bosnia and Herzegovina)",
                denomination: "2h", year: "1918", designSubject: "Bosnian Girl",
                textOnStamp: "Босна и Херцеговина ДРЖАВА С. Х. С. 1918")
            precondition(match(bosnia).scottMatch?.candidates.first?.number == "1L17")
            bosnia.textOnStamp = "BOSNIEN-HERZEGOWINA"
            precondition(match(bosnia).scottMatch == nil)
        }

        // This issuing authority was added in the 2027 catalog.
        let countries = StampCatalog.countryNames()!
        precondition(countries.contains("Viet Cong") && Set(countries).count == countries.count)
        var newer = StampIdentification(country: "Viet Cong", denomination: "20xu", year: "1965",
            designSubject: "Nguyen Van Troi, revolutionary martyr")
        precondition(match(newer).scottNumber == nil) // #10 and the #9-11 set have the same description
        newer.format = "Single"
        precondition(match(newer).scottNumber == "10")
        let directory = CommandLine.arguments[1]
        let photo = UIImage(contentsOfFile: directory + "/onboardingFR5Stamp2.imageset/onboarding-fr5-stamp2.jpg")!
        let front = try ImageStorage.jpegData(for: photo, maxDimension: 1200, compressionQuality: 0.68)
        var goose = StampIdentification(country: "Canada", scottNumber: "2401",
            denomination: "Permanent (P)", year: "2010", designSubject: "Wawa Goose in Ontario",
            textOnStamp: "Wawa Goose Bernache de Wawa Canada P")
        let undecided = match(goose)
        precondition(undecided.scottMatch?.recommendedNumber == nil)
        precondition(undecided.scottNumber == goose.scottNumber)
        precondition(Set(undecided.scottMatch!.candidates.map(\.number)).isSuperset(of: ["2397c", "2400"]))
        precondition(match(goose, front: Data()).scottNumber == "2401")
        goose.perforation = "Die-cut"
        let punched = match(goose, front: front)
        precondition(punched.scottNumber == "2397c" && punched.scottMatch?.originalNumber == "2401")
        precondition(punched.year == goose.year && punched.perforation == goose.perforation)
        precondition(match(goose).scottNumber == "2400")
        let frontURL = URL(fileURLWithPath: directory + "/onboardingFR5Stamp2.imageset/onboarding-fr5-stamp2.jpg")
        let saved = await StampCatalog.suggestions(for: goose, frontURL: frontURL)
        precondition(saved?.recommendedNumber == "2397c" && goose.scottNumber == "2401")
        let encoded = try JSONEncoder().encode(punched)
        let restored = try JSONDecoder().decode(StampIdentification.self, from: encoded)
        precondition(restored.scottNumber == "2397c" && restored.scottMatch == nil)

        // Joined blocks have a unit price as well as a group price. Never let a
        // clearly incompatible booklet or a single become the automatic result
        // when the image index, the comparison or a member is unavailable.
        var joined = StampIdentification(country: "Canada", scottNumber: "1817a",
            denomination: "46 cents", year: "1999", designSubject: "Children's Art Millennium",
            format: "Block of 4", shortDesc: "Canada 1999 46c Children's Art Millennium Block of 4")
        for price in ["46 cents", "4x46c", "4 × 46¢", "46c each", "46 cents (each)"] {
            joined.denomination = price
            let withheld = match(joined)
            precondition(withheld.scottNumber == nil && withheld.scottMatch?.originalNumber == "1817a", price)
            precondition(withheld.year == "1999" && withheld.shortDesc == joined.shortDesc)
            precondition(match(joined, front: Data([0])).scottNumber == nil)
        }
        joined.format = "Plate Block"
        joined.scottNumber = "1862a"
        precondition(match(joined).scottNumber == "1862a")
        joined.format = "Booklet Pane"
        joined.scottNumber = "1817a"
        joined.denomination = "95 cents"
        precondition(match(joined).scottNumber == "1817a")

        let hauler = StampIdentification(country: "Australia", scottNumber: "2100",
            denomination: "50c (50 Cents)", year: "2005", designSubject: "Mining excavator loading a haul truck",
            perforation: "14", textOnStamp: "50c HEAVY HAULERS AUSTRALIA")
        precondition(match(hauler).scottNumber == "2839")
        var measured = hauler
        measured.designSubject = "Hydraulic mining face shovel loading a haul truck"
        measured.perforation = "14.5 x 14"
        precondition(match(measured).scottNumber == "2839")
        measured.perforation = "8"
        precondition(match(measured).scottNumber == "2100")
        var ambiguous = hauler
        ambiguous.designSubject = "Mining excavator and dump truck"
        precondition(match(ambiguous).scottNumber == "2100")
        precondition(match(ambiguous).scottMatch?.candidates.first?.number == "2839")
        var changed = hauler
        changed.denomination = "50c ($5)"
        precondition(match(changed).scottNumber == "2100")
        let johnson = StampIdentification(country: "Liberia", scottNumber: "113",
            denomination: "5 Dollars", year: "1906", designSubject: "President Hilary R. W. Johnson",
            textOnStamp: "1884 1892 FIVE DOLLARS")
        precondition(match(johnson).scottNumber == "49")
        let correct = StampIdentification(country: "Mauritania", scottNumber: "3",
            denomination: "4 Centimes", year: "1906", designSubject: "General Louis Faidherbe")
        precondition(match(correct).scottMatch?.recommendedNumber == "3")

        var credo = StampIdentification(country: "U.S.A.", scottNumber: "1141",
            denomination: "4¢", year: "1960", designSubject: "Francis Scott Key quotation")
        precondition(match(credo).scottNumber == "1142")
        let suggestions = await StampCatalog.suggestions(for: credo)
        precondition(suggestions?.recommendedNumber == "1142" && credo.scottNumber == "1141")
        precondition(StampCatalog.resolve([credo], front: nil, database: nil) == [credo])
        let multi = StampCatalog.resolve([goose, credo], front: front)
        precondition(multi.map(\.scottNumber) == ["2400", "1142"])
        credo.isPostalStationery = true
        precondition(match(credo) == credo)
        credo.isPostalStationery = false
        credo.country = "Unknown"
        precondition(match(credo) == credo)
        credo.country = "United States"
        credo.designSubject = ""
        precondition(match(credo) == credo)
        let air = StampIdentification(isBackOfBook: true, country: "United States", scottNumber: "C2",
            denomination: "24 cents", year: "1918", designSubject: "Curtiss Jenny")
        precondition(match(air).scottNumber == "C2")
        precondition(match(air).scottMatch?.candidates.contains(where: { $0.number == "C3" }) == true)

        // Test complete issuer names and amounts using the actual catalog, including
        // historical country names, initials, differing punctuation, and overprints.
        var island = StampIdentification(country: "Vancouver Island", scottNumber: "2",
            denomination: "5 Cents", year: "1865", designSubject: "Queen Victoria", perforation: "14")
        for country in ["Vancouver Island", "British Columbia", "Vancouver Island, Canada",
                        "Canada – British Columbia & Vancouver Island", "British Columbia and Vancouver Island"] {
            island.country = country
            for face in ["5 Cents", "5¢", "Five cents", "5c (5 cents)"] {
                island.denomination = face
                let result = match(island)
                precondition(result.scottNumber == "5" && result.scottMatch?.originalNumber == "2")
                precondition(result.country == country && result.denomination == face)
            }
        }
        island.country = "Vancouver Island"
        island.perforation = "Imperforate"
        precondition(match(island).scottNumber == "3")
        for other in ["5 dollars", "5c on 3d", "5c ($5)", "5d", "5c + 2c", "5 x 5c"] {
            island.denomination = other
            precondition(match(island) == island)
        }
        island.country = "Vancouver Island Expedition"
        island.denomination = "5c"
        precondition(match(island) == island)

        var pence = StampIdentification(country: "Newfoundland", scottNumber: "15A",
            denomination: "1 Penny", year: "1857", designSubject: "Royal Crown and Heraldic Flowers",
            perforation: "Imperforate")
        for name in ["Newfoundland", "Newfoundland (Canada)", "Dominion of Newfoundland", "Canada - Newfoundland"] {
            pence.country = name
            for amount in ["1 Penny", "One penny", "1 d.", "1p", "1d (One Penny)"] {
                pence.denomination = amount
                precondition(match(pence).scottMatch?.candidates.first?.number == "1")
            }
        }
        pence.year = ""
        let uncertain = match(pence)
        precondition(uncertain.scottNumber == "15A" && uncertain.scottMatch?.recommendedNumber == nil)
        precondition(uncertain.scottMatch!.candidates.count > 1)

        func choices(_ country: String, _ amount: String, _ year: String, _ design: String) -> [String] {
            let stamp = StampIdentification(country: country, denomination: amount, year: year, designSubject: design)
            return match(stamp).scottMatch?.candidates.map(\.number) ?? []
        }
        // A state overprint may retain the name of a different base issue.
        do {
            var state = StampIdentification(country: "Pahang", denomination: "4 cents on 8 cents",
                year: "1899", designSubject: "Tiger head", textOnStamp: "PERAK Pahang Four cents")
            for alias in ["Pahang", "Malaya - Pahang", "Pahang (British Malaya)"] {
                state.country = alias
                let resolved = match(state)
                precondition(resolved.country == alias && resolved.scottMatch?.candidates.contains { $0.number == "25" } == true)
            }
            for ambiguous in ["Malaya", "Pahang Expedition", "Pahang and Perak"] {
                state.country = ambiguous
                precondition(match(state).scottMatch == nil)
            }
            state.country = "Pahang"
            state.textOnStamp = "PERAK FEDERATED MALAY STATES"
            precondition(match(state).scottMatch == nil)
            for alias in ["Perak", "Perak (Malaya)", "Malay States - Perak"] {
                precondition(choices(alias, "4 cents", "1935", "Sultan Iskandar").contains("71"))
            }
            let title = "Holy Family by Rubens"
            precondition(choices("Central African Empire", "60 francs", "1978", title).contains("318"))
            precondition(choices("Central African Empire", "60 francs", "1974", title).isEmpty)
            var air = StampIdentification(country: "Empire Centrafricain", denomination: "500 F", year: "1974",
                designSubject: "Overprinted EMPIRE CENTRAFRICAIN", textOnStamp: "EMPIRE CENTRAFRICAIN 1974")
            precondition(match(air).scottMatch?.candidates.contains { $0.number == "C159" } == true)
            air.textOnStamp = "BRITISH CENTRAL AFRICA"
            air.year = "1977"
            precondition(match(air).scottMatch == nil)
            var provisional = StampIdentification(country: "Yugoslavia (Croatia-Slavonia)", year: "1918",
                textOnStamp: "MAGYAR KIR. POSTA HRVATSKA S H S")
            precondition(StampCatalog.croatiaSlavonia(provisional))
            provisional.country = "Croatia"
            precondition(!StampCatalog.croatiaSlavonia(provisional))
            provisional.country = "Croatia-Slavonia"
            provisional.textOnStamp = "MAGYAR KIR. POSTA"
            precondition(!StampCatalog.croatiaSlavonia(provisional))
        }

        // Local provisional and service stamps must show the relevant inscription.
        do {
            typealias Service = StampVisualMatcher.Service
            var marked = StampIdentification(isBackOfBook: true, stampCategory: "Occupation", country: "Hungary",
                scottNumber: "1N16", year: "1919", variety: "Occupation française overprint in red",
                textOnStamp: "40 FILLÉR 40 MAGYAR KIR POSTA Occupation française")
            precondition(Service.recognized(marked) == .frenchOccupation)
            precondition(!Service.frenchOccupation.accepts("1NJ9") && !Service.frenchOccupation.acceptsBase("1N9a"))
            marked.textOnStamp = "40 FILLÉR 40 MAGYAR KIR POSTA"
            precondition(Service.recognized(marked) == nil)
            marked = StampIdentification(isBackOfBook: true, stampCategory: "Postage Due", country: "Croatia-Slavonia",
                scottNumber: "1LJ1", year: "1918", variety: "Blue overprint", textOnStamp: "MAGYAR HRVATSKA SHS")
            precondition(Service.recognized(marked) == .croatianDue && !Service.croatianDue.accepts("1LJ1"))
            marked.scottNumber = "1LJ1a"
            precondition(Service.recognized(marked) == nil)
            marked = StampIdentification(isBackOfBook: true, stampCategory: "Official", country: "Sudan",
                scottNumber: "O9", variety: "O.S.G.S. Overprint", textOnStamp: "SUDAN POSTAGE O.S.G.S.")
            precondition(Service.recognized(marked) == .official)
            marked.textOnStamp = "SUDAN POSTAGE S.G."
            precondition(Service.recognized(marked) == nil)
            marked = StampIdentification(isBackOfBook: false, stampCategory: "General Issues", country: "Turkey",
                scottNumber: "135", year: "1908", designSubject: "Imperial Tughra", variety: "Black Ottoman overprint")
            precondition(Service.reviewNewspapers(marked, issuer: "Turkey", year: 1908))
            precondition(!Service.reviewNewspapers(marked, issuer: "Turkey", year: 1990))
            precondition(!Service.reviewNewspapers(marked, issuer: "Egypt", year: 1908))
            marked.variety = "Possible Ottoman overprint"
            precondition(!Service.reviewNewspapers(marked, issuer: "Turkey", year: 1908))
        }
        do {
            var surcharge = StampIdentification(isBackOfBook: false, stampCategory: "General Issues", country: "Denmark",
                scottNumber: "64", denomination: "15 øre on 24 øre", year: "1904", designSubject: "Coat of Arms",
                format: "Single", perforation: "12.75", variety: "15 øre surcharge on 24 øre",
                textOnStamp: "DANMARK 24 POSTFRIM. 24 ØRE 15 15 ØRE")
            precondition(match(surcharge).scottNumber == "56")
            surcharge.textOnStamp += " 10 ØRE"
            precondition(match(surcharge).scottNumber == "64")
            surcharge.textOnStamp = "DANMARK 24 ØRE 15 ØRE"
            surcharge.variety = "24 øre on 15 øre surcharge"
            precondition(match(surcharge).scottNumber == "64")
            for conflict in ["15d surcharge on 24d", ".15 øre surcharge on .24 øre", "Inverted 15 øre surcharge on 24 øre"] {
                surcharge.variety = conflict
                precondition(match(surcharge).scottNumber == "64")
            }
            var donation = StampIdentification(isBackOfBook: true, stampCategory: "Semi-Postal", country: "Laos",
                scottNumber: "B2", denomination: "10 + 1 kip", year: "1960", designSubject: "World Refugee Year",
                format: "Single", variety: "World Refugee Year overprint",
                textOnStamp: "ROYAUME DU LAOS + 1K POSTES 10 K ANNEE MONDIALE DU REFUGIE 1959-1960")
            precondition(match(donation).scottNumber == "B5")
            for invalid in ["+ 1K POSTES 10 K", "+10K 1K", "+1K 10K 3K", "+1K 10K 1959-1960"] {
                donation.textOnStamp = "ROYAUME DU LAOS " + invalid
                precondition(match(donation).scottNumber == "B2")
            }
            donation.textOnStamp = "ROYAUME DU LAOS +1K 10K ໑໐+2K ANNEE MONDIALE DU REFUGIE 1959-1960"
            precondition(match(donation).scottNumber == "B2")
            let legend = ".25 SRI LANKA 1978-02-04 .15"
            precondition(StampVisualMatcher.decimalSurcharge("25c on 15c", legend: legend, year: 1979))
            for invalid in [legend + " .05", ".15 .25", ".25 .15?", "25 .15", ".25 1980-02-04 .15", "1.25 .15"] {
                precondition(!StampVisualMatcher.decimalSurcharge("25c on 15c", legend: invalid, year: 1979))
            }
            precondition(!StampVisualMatcher.decimalSurcharge("25k on 15k", legend: legend, year: 1979))
        }

        let soccer = "Soccer and gold medal of First African Games"
        for name in ["Republic of the Congo", "Congo-Brazzaville", "République du Congo"] {
            precondition(choices(name, "15fr", "1966", soccer).contains("148"))
        }
        for name in ["DR Congo", "Democratic Republic of the Congo"] {
            precondition(choices(name, "25k", "1969", "Kinshasa Fair Emblem and Cotton Boll").contains("641"))
            precondition(!choices(name, "15fr", "1966", soccer).contains("148"))
        }
        precondition(choices("Congo", "15fr", "1966", soccer).isEmpty)
        let weather = "Fourth World Meteorological Day"
        precondition(choices("Congo-Brazzaville", "50fr", "1964", weather).contains("111"))
        precondition(choices("Republic of the Congo", "50fr", "1964", weather).isEmpty)
        var congo = StampIdentification(country: "Republic of the Congo", denomination: "50fr", year: "1964",
            designSubject: weather, textOnStamp: "AFRIQUE ÉQUATORIALE FRANÇAISE")
        precondition(match(congo).scottMatch?.candidates.contains { $0.number == "111" } == true)
        congo.textOnStamp = "CONGO BELGE"
        precondition(match(congo).scottMatch == nil)
        precondition(choices("Nova Scotia", "1 penny", "1853", "Queen Victoria").contains("1"))
        precondition(choices("New Brunswick", "12 1/2 cents", "1860", "Steam Sailing Ship").contains("10"))
        precondition(choices("P.E.I.", "Two pence", "1861", "Queen Victoria").contains("1"))
        precondition(choices("U.K.", "1d", "1840", "Queen Victoria").contains("1"))
        precondition(choices("Great Britain", "1 new penny", "1840", "Queen Victoria").isEmpty)
        precondition(choices("Great Britain", "1 new penny", "1971", "Queen Elizabeth").contains("623"))
        precondition(!choices("GB", "1d", "1971", "Queen Elizabeth").contains("623"))
        for value in ["1½d", "1 1/2 pence", "1.5d"] {
            precondition(choices("United Kingdom", value, "1860", "Queen Victoria").contains("31"))
        }
        precondition(!choices("GB", "11/2d", "1860", "Queen Victoria").contains("31"))
        precondition(choices("Tasmania", "1d", "1853", "Queen Victoria").contains("1"))
        precondition(choices("Liberia", "$5.00", "1892", "President Johnson").contains("49"))

        // Isolate historical authorities even where designs, currencies and names overlap.
        for name in ["Madagascar", "French Madagascar", "Malagasy Republic"] {
            precondition(choices(name, "1c", "1903", "Zebu Tree Lemur").contains("63"))
        }
        precondition(choices("Madagascar", "1p", "1884", "B C M Arms").contains("1"))
        precondition(choices("Madagascar", "1c", "", "Zebu Tree Lemur").isEmpty)
        precondition(choices("St. Marie de Madagascar", "1c", "1903", "Zebu Tree Lemur").isEmpty)
        for name in ["French Somali Coast", "French Somaliland", "Côte française des Somalis"] {
            precondition(choices(name, "2Fr", "1915", "Djibouti Addis Ababa railroad bridge").contains("116"))
        }
        precondition(choices("British Somaliland", "2r", "1903", "Queen Victoria").contains("10"))
        precondition(choices("Somaliland", "2r", "1903", "Queen Victoria").isEmpty)
        var benadir = StampIdentification(country: "Italian Somaliland (Benadir)", denomination: "1b",
            year: "1903", designSubject: "Elephant", textOnStamp: "R POSTE ITALIANE BENADIR")
        precondition(match(benadir).scottMatch?.candidates.first?.number == "1")
        benadir.textOnStamp += " ERITREA"
        precondition(match(benadir).scottMatch == nil)
        var protectorate = StampIdentification(country: "Morocco", denomination: "2p on 2fr",
            year: "1914", designSubject: "Liberty & Peace")
        protectorate.issuerType = "French Protectorate"
        precondition(match(protectorate).scottMatch?.candidates.contains { $0.number == "53" } == true)
        protectorate.issuerType = ""
        precondition(match(protectorate).scottMatch?.candidates.contains { $0.number == "53" } != true)
        protectorate.textOnStamp = "MAROC PROTECTORAT FRANÇAIS"
        precondition(match(protectorate).scottMatch?.candidates.contains { $0.number == "53" } == true)
        protectorate.year = "1970"
        precondition(match(protectorate).scottMatch == nil)

        // Resolve complete historical names without matching another agency
        // or interpreting a contradictory overprint as an ordinary issue.
        for name in ["Oman", "Muscat", "Oman (Muscat and Oman)", "British Postal Agencies in Eastern Arabia"] {
            precondition(choices(name, "2½a", "1953", "Coronation Issue").contains("52"))
        }
        var agency = StampIdentification(country: "British Postal Agencies in Eastern Arabia",
            denomination: "2½a", year: "1953", designSubject: "Coronation Issue", textOnStamp: "KUWAIT")
        precondition(match(agency).scottMatch == nil)
        agency.textOnStamp = ""
        agency.year = "1972"
        precondition(match(agency).scottMatch == nil)
        precondition(choices("Eastern Arabia", "2½a", "1953", "Coronation Issue").isEmpty)
        precondition(choices("Orange River Colony", "3p", "1903", "King Edward VII").contains("65"))
        precondition(choices("Orange River Colony", "3p", "1868", "Orange Tree").isEmpty)
        precondition(choices("Réunion", "02c on 20c", "1891", "Dubois").contains("29"))
        var occupied = StampIdentification(isBackOfBook: true, country: "Alsace (German Occupation)",
            scottNumber: "N34", denomination: "15pf", year: "1940", designSubject: "Hindenburg overprinted in black",
            textOnStamp: "Elsaß Deutsches Reich")
        let territories = match(occupied)
        precondition(territories.scottMatch?.candidates.contains { $0.number == "N34" } == true)
        precondition(territories.scottMatch?.recommendedNumber == nil)
        occupied.textOnStamp = "Lothringen Deutsches Reich"
        precondition(match(occupied).scottMatch == nil)
        occupied.country = "German Occupation of Lorraine"
        precondition(match(occupied).scottMatch?.candidates.contains { $0.number == "N50" } == true)
        occupied.scottNumber = "C34"
        precondition(match(occupied).scottMatch == nil)

        // A surcharge has two independent prices. Do not infer a unit from
        // another country, lose a fraction, or accept a different base value.
        func price(_ issuer: String, _ value: String) -> String {
            StampCatalog.denomination(value, issuer: issuer, oldPence: issuer == "Bermuda")
        }
        // Empty historical headings can be recovered from a catalog set when
        // both dates, the price and the overprint agree with the printed legend.
        do {
            let item = StampIdentification(isBackOfBook: false, stampCategory: "Commemorative", country: "Hejaz",
                scottNumber: "42", denomination: "1/8 Piastre", year: "1924", format: "Single",
                variety: "Gold Caliphate Overprint", textOnStamp: "بريد الحكومة العربية الهاشمية ١/٨ ثمن قرش تذكار إعلان شعبان ١٣٤٢")
            let recovered = match(item)
            precondition(recovered.country == "Hejaz" && recovered.scottNumber == "L42")
            precondition(recovered.scottMatch?.originalNumber == "42")
            var other = item
            other.country = "Kingdom of Hejaz"
            other.scottNumber = "43"
            other.denomination = "½ Piastre"
            other.textOnStamp = item.textOnStamp.replacingOccurrences(of: "١/٨ ثمن", with: "١/٢ نصف")
            precondition(match(other).scottNumber == "L43")
            for estimate in ["L42a", "42a", "LJ42", "43", "99"] {
                other = item
                other.scottNumber = estimate
                precondition(match(other).scottNumber == estimate)
            }
            other = item
            other.year = "1922"
            precondition(match(other).scottNumber == "42")
            other = item
            other.textOnStamp = item.textOnStamp.replacingOccurrences(of: "١٣٤٢", with: "١٣٤٠")
            precondition(match(other).scottNumber == "42")
            other = item
            other.textOnStamp = item.textOnStamp.replacingOccurrences(of: "١/٨ ثمن", with: "١/٢ نصف")
            precondition(match(other).scottNumber == "42")
            other = item
            other.variety = "Possible inverted Gold Caliphate overprint"
            precondition(match(other).scottNumber == "42")
            other = item
            other.format = "Pair"
            precondition(match(other).scottNumber == "42")

            var office = StampIdentification(isBackOfBook: false, stampCategory: "Offices Abroad",
                country: "German Post Offices in China", denomination: "3 pfennig", year: "1901",
                designSubject: "Horizontally overprinted in black", format: "Single", textOnStamp: "REICHSPOST CHINA")
            precondition(match(office).scottMatch?.candidates.contains { $0.number == "24" } == true)
            office.textOnStamp = "DEUTSCHES REICH"
            precondition(match(office).scottMatch == nil)

            var due = StampIdentification(isBackOfBook: true, stampCategory: "Occupation",
                country: "Serbia (German Occupation)", scottNumber: "2NJ11", year: "1941",
                variety: "Black diagonal SERBIEN overprint", textOnStamp: "PORTO 20 DIN JUGOSLAVIJA SERBIEN")
            precondition(StampCatalog.serbianOccupationDue(due))
            due.stampCategory = "Postage Due"
            due.country = "Serbia"
            precondition(StampCatalog.serbianOccupationDue(due))
            due.scottNumber = "2N11"
            precondition(!StampCatalog.serbianOccupationDue(due))
            due.scottNumber = "2NJ11"
            due.textOnStamp = "PORTO 20 DIN JUGOSLAVIJA"
            precondition(!StampCatalog.serbianOccupationDue(due))
            due = StampIdentification(country: "Yugoslavia (Croatia)", year: "1918",
                textOnStamp: "HRVATSKA 12 S H S MAGYAR KIR. POSTA FILLER")
            precondition(StampCatalog.croatiaSlavonia(due))
            due.year = "1941"
            precondition(!StampCatalog.croatiaSlavonia(due))
        }

        // Only collapse unambiguous comma groups with a local currency.
        for (issuer, reading, expected) in [
            ("Bolivia", "5,000 Bolivianos (surcharged on 5 Bolivianos)", "5000b on 5b"),
            ("Bolivia", "60 centavos on 1,400,000 Bs.", "60c on 1400000b"),
            ("Bolivia", "10,000b", "10000b"),
            ("Bolivia", "5,50 Bolivianos", "5.5b"),
            ("Colombia", "2,000 pesos", "2000p"),
            ("Turkey", "125,000 lira", "125000l"),
            ("Yugoslavia", "400,000,000 dinara", "400000000d"),
            ("Denmark", "10 + 5 øre", "10o+5o"),
            ("Denmark", "10o + 5o", "10o+5o"),
            ("Sweden", "10 + 5 öre", "10o+5o"),
            ("Norway", "1 kr + 25 øre", "1k+25o")
        ] {
            precondition(price(issuer, reading) == expected, reading)
        }
        for value in ["5,000", "5,000 francs", "5,000b + 1b", "5,000b on 5b", "05,000b", "5,0,00b", "5,0000b"] {
            precondition(price("Bolivia", value) != "5000b", value)
        }
        precondition(price("Bolivia", "5.000 Bolivianos") != "5b")
        precondition(price("Bolivia", "5,000b on 5b") != price("Bolivia", "5b on 5,000b"))
        for value in ["10 øre", "15 øre", "5 + 10 øre", "10 on 5 øre", "10 + 5 kroner", "10 + 5 + 3 øre"] {
            precondition(price("Denmark", value) != "10o+5o", value)
        }
        for value in ["¹/₈pi", "1/8 Piastre", "⅛ pi", "١/٨ قرش", "1⁄8 piaster"] {
            precondition(price("Saudi Arabia", value) == "0.125pi", value)
        }
        precondition(price("Saudi Arabia", "1 1/8 piastres") == "1.125pi")
        precondition(price("Saudi Arabia", "⅛pi on ½pi") == "0.125pi on 0.5pi")
        for value in ["1/80 pi", "11/8 pi", "¼pi", "1/8g", "1/8pi on 1/2pi"] {
            precondition(price("Saudi Arabia", value) != "0.125pi", value)
        }
        precondition(StampCatalog.gauge("12 3/4") == 12.75...12.75)
        precondition(StampCatalog.gauge("11 1/4 x 14 1/2") == 11.25...14.5)
        do {
            var francs = StampIdentification(country: "Monaco", denomination: "2.25 francs",
                variety: "Black surcharge POSTES 2f25 on 2 Francs", textOnStamp: "POSTES 2f25 / 2 Fcs")
            precondition(StampVisualMatcher.printedFrancPair("2.25fr", stamp: francs) == "2.25fr on 2fr")
            for legend in ["2f25", "POSTES 2f25 / 3 Fc", "2 FCS 2f15", "2 FCS 2f25 1950", "2 FCS 2f25?"] {
                francs.textOnStamp = legend
                precondition(StampVisualMatcher.printedFrancPair("2.25fr", stamp: francs) == nil)
            }
            var thousands = StampIdentification(country: "Bolivia", denomination: "4,000 Bolivianos on 4 Bolivianos",
                variety: "Black surcharge Bs. 4.000.- on 4 Bs.", textOnStamp: "Bs. 4.000.- CORREOS DE BOLIVIA 4 Bs.")
            precondition(StampVisualMatcher.repeatedThousands("4000b on 4b", stamp: thousands))
            for legend in ["4.000 / 4", "Bs. 4.00 / 4 Bs.", "Bs. 4.000 / 5 Bs.", "Bs. 4.000 / 4 Bs. 10"] {
                thousands.textOnStamp = legend
                precondition(!StampVisualMatcher.repeatedThousands("4000b on 4b", stamp: thousands))
            }
        }
        do {
            let label = "Red Cross overprinted \"VIII VUETA/CICLISTICA\""
            var race = StampIdentification(country: "Guatemala",
                variety: "Green overprint 'VIII VUELTA CICLISTICA'",
                textOnStamp: "GUATEMALA AEREO VIII VUELTA CICLISTICA 1 CT")
            precondition(StampVisualMatcher.confirmsInscription(label, stamp: race))
            precondition(!StampVisualMatcher.confirmsInscription("Red Cross overprinted VII VUETA/CICLISTICA", stamp: race))
            precondition(!StampVisualMatcher.confirmsInscription("Red Cross overprinted VIII VUETA/CICISTICA", stamp: race))
            precondition(!StampVisualMatcher.confirmsInscription("Overprinted VIII VUELTA", stamp: race))
            race.textOnStamp = "GUATEMALA AEREO 1 CT"
            precondition(!StampVisualMatcher.confirmsInscription(label, stamp: race))
            precondition(StampCatalog.denomination("1 Frank", issuer: "Albania", oldPence: false) == "1f")

            var soles = StampIdentification(country: "Peru", denomination: "50.00 Soles on 2.60 Soles",
                variety: "50.00 red surcharge on 2.60 Soles", textOnStamp: "PERU AEREO 50.00 LIMA-1935 S/2.60")
            precondition(StampVisualMatcher.decimalPricePair("50s on 2.6s", stamp: soles, issued: 1976))
            for other in ["50.00 S/2.06", "50.00 $2.60", "50.00 LIMA-1980 S/2.60", "50.00 S/2.60 5.00",
                          "50.0 S/2.60", "2.60 S/50.00", "50.00 S/2.600"] {
                soles.textOnStamp = other
                precondition(!StampVisualMatcher.decimalPricePair("50s on 2.6s", stamp: soles, issued: 1976))
            }
            var pence = StampIdentification(country: "St. Vincent", denomination: "3 pence on 1 penny",
                variety: "Black THREE PENCE surcharge on 1d", textOnStamp: "ST VINCENT ONE PENNY THREE PENCE")
            precondition(StampVisualMatcher.writtenPencePair("3p on 1p", stamp: pence))
            pence.textOnStamp = "ST VINCENT FOUR PENCE THREE PENCE"
            precondition(!StampVisualMatcher.writtenPencePair("3p on 1p", stamp: pence))
            pence.textOnStamp = "ST VINCENT THREE PENCE"
            pence.variety = "Black THREE PENCE surcharge on 4d"
            precondition(!StampVisualMatcher.writtenPencePair("3p on 1p", stamp: pence))
        }
        precondition(StampVisualMatcher.printedSurcharge("5000b on 5b", legend: "Bs. 5.000.- / CORREOS / 5 Bs."))
        for legend in ["Bs. 5.00.- 5 Bs.", "5 Bs.", "5.000 / 50", "5.000 / 5?", "5.000 / 5 / 2", "5 / 5.000"] {
            precondition(!StampVisualMatcher.printedSurcharge("5000b on 5b", legend: legend))
        }
        precondition(StampVisualMatcher.printedSurcharge("4b on 1b", legend: "1842 – 1942 / 1,00 / Bs. 4,00", endingIn: 1942))
        for legend in ["1842-1943 1,00 4,00", "1842-1942 4,00 1,00", "1842-1942 1,00 4,50", "1842-1942 1,00 4,00 2,00"] {
            precondition(!StampVisualMatcher.printedSurcharge("4b on 1b", legend: legend, endingIn: 1942))
        }
        // Keep the old and new values in order, including signs and mixed fractions.
        for (issuer, reading, catalog) in [
            ("Portugal", "80 Réis (on 150 Réis)", "80 on 150r"),
            ("Portugal", "15r on 5r", "15 on 5r"),
            ("Malaya - Perak", "3 cents on $1", "3c on $1"),
            ("Malaya - Perak", "3 cents (surcharged on 1 dollar)", "3c on $1"),
            ("Malaya - Johore", "50 cents on 5 dollars", "50c on $5"),
            ("Yugoslavia", "10 Kruna on 2 Heller", "10k on 2h"),
            ("French Offices in Turkey", "3 piastres on 75 centimes", "3pia on 75c"),
            ("German Offices in Turkey", "10 Para (on 5 Pfennig)", "10pa on 5pf"),
            ("German Offices in Turkey", "1 1/2 Piaster on 30 Pfennig", "1-1/2pi on 30pf"),
            ("German Offices in Turkey", "1¼ Piastres on 25 Pfennige", "1-1/4pi on 25pf")
        ] {
            let normalized = StampCatalog.catalogDenomination(catalog, issuer: issuer, oldPence: false)
            precondition(price(issuer, reading) == normalized && normalized.contains(" on "), reading)
        }
        for (issuer, reading, catalog) in [
            ("Portugal", "80 on 150r", "80 on 150r"), // The missing unit is supplied only for the catalog.
            ("Portugal", "80 centavos on 150r", "80 on 150r"),
            ("Portugal", "80r on 150 escudos", "80 on 150e"),
            ("Brazil", "80r on 150r", "80 on 150r"),
            ("Malaya - Perak", "3 cents on 1 cent", "3c on $1"),
            ("Malaya - Perak", "3 cents on $10", "3c on $1"),
            ("Malaya - Perak", "3 cents", "3c on $1"),
            ("Malaya - Perak", "3 cents on $1 on $2", "3c on $1"),
            ("German Offices in Turkey", "11/2 piastres on 30pf", "1-1/2pi on 30pf"),
            ("German Offices in Turkey", "1½ piastres on 30 marks", "1-1/2pi on 30pf")
        ] {
            precondition(price(issuer, reading) != StampCatalog.catalogDenomination(catalog, issuer: issuer, oldPence: false), reading)
        }

        for stampPrice in ["2½", "2 1/2"] {
            let legend = "1922 / \(stampPrice) TWO PENCE HALFPENNY \(stampPrice)"
            precondition(StampVisualMatcher.datedHalfpence("2.5d", legend: legend, year: 1922))
            precondition(!StampVisualMatcher.datedHalfpence("2.5d", legend: legend, year: 1923))
            precondition(!StampVisualMatcher.datedHalfpence("2.5d", legend: legend + " 3", year: 1922))
            precondition(!StampVisualMatcher.datedHalfpence("2.5c", legend: legend, year: 1922))
            precondition(!StampVisualMatcher.datedHalfpence("1.5d", legend: legend, year: 1922))
        }
        for malformed in ["1922 1/2 HALFPENNY 2 1/2", "2 1/21922 HALFPENNY 2 1/2",
                          "1922 12½ HALFPENNY 2½", "2 1922 1/2 HALFPENNY 2½"] {
            precondition(!StampVisualMatcher.datedHalfpence("2.5d", legend: malformed, year: 1922))
        }

        // Surtaxes retain both prices, the currency and their order.
        for reading in ["10 + 1 Kip", "10 kips + 1 kip", "10k+1k", "10 ກີບ + 1 ກີບ"] {
            precondition(price("Laos", reading) == "10k+1k", reading)
        }
        for reading in ["10 Kip", "11 Kip", "10 Kip on 1 Kip", "10+1 piastres", "1+10 Kip", "10+1+1 Kip"] {
            precondition(price("Laos", reading) != "10k+1k", reading)
        }
        precondition(price("Thailand", "10+1 Kip") != "10k+1k")
        precondition(price("Iran (Persia until 1935)", "13 Chahis") == "13c")
        precondition(price("Iran (Persia until 1935)", "6 Chahis on 5s") == "6c on 5s")
        precondition(price("Iran (Persia until 1935)", "6 Chahis on 5s") != "6c on 5c")
        precondition(price("Germany", "2 1/2 Groschen") == "2.5gr")
        precondition(price("Germany", "2½gr on 2½gr") == "2.5gr on 2.5gr")
        precondition(price("Austria", "30 + 20 Groschen") == "30g+20g")
        precondition(price("Austria", "30g + 20g") == "30g+20g")
        precondition(price("Germany", "30 + 20 Groschen") != "30g+20g")
        precondition(price("Austria", "30 + 20 + 10 Groschen") != "30g+20g")
        precondition(price("Austria", "2½ Groschen") == "2.5g")
        precondition(price("Germany", "9 Kreuzer") == "9kr")
        precondition(price("Yugoslavia", "1 Fillér") == "1f")
        precondition(price("Serbia", "1 Fillér") != "1f")

        // Repair a mistyped separator only in the catalog and only between complete amounts.
        for separator in ["of", "om", "ib", "0n", "in"] {
            let pair = "1m " + separator + " 3m"
            precondition(StampCatalog.catalogDenomination(pair, issuer: "Germany", oldPence: false) == "1m on 3m")
            precondition(price("Germany", pair) != "1m on 3m")
        }
        for label in ["1m on half of 3m", "1m of 3m on 4m", "1m of 3", "1m of 3m?", "1m of 3m+4m"] {
            precondition(StampCatalog.catalogDenomination(label, issuer: "Germany", oldPence: false) != "1m on 3m")
        }
        for country in ["Gabon", "Congo Republic", "Central African Republic"] {
            precondition(price(country, "250F on 500 Francs") == "250fr on 500fr")
        }
        let decimal = StampCatalog.SurchargeReview(["0.25c", "2.5r"])!
        precondition(decimal.allows("0.25c on 2.5c", sameYear: true, marked: ""))
        for amount in ["0.25c on 2c", "0.25c on 2.55c", "0.25r on 2.5c", "0.25c on 2.5c+1c"] {
            precondition(!decimal.allows(amount, sameYear: true, marked: ""))
        }
        let marks = StampCatalog.SurchargeReview(["250fr", "500fr"])!
        precondition(marks.allows("250fr", sameYear: true, marked: ""))
        precondition(marks.allows("260fr", sameYear: true, marked: "Red overprint"))
        precondition(!marks.allows("260fr", sameYear: false, marked: "Red overprint"))
        precondition(!marks.allows("260fr", sameYear: true, marked: ""))
        precondition(!marks.allows("260c", sameYear: true, marked: "Red overprint"))
        precondition(!marks.allows("360fr", sameYear: true, marked: "Red overprint"))
        let successive = StampCatalog.SurchargeReview(["2pa", "5pa"])!
        precondition(successive.allows("2paon5paon1pi", sameYear: true, marked: ""))
        precondition(!successive.allows("2paon5pion1pi", sameYear: true, marked: ""))
        // Similar base denominations may broaden the photo search, but must
        // never silently become equivalent face values.
        for (country, reading, normalized) in [
            ("Macau", "6 avos on 15 réis", "6a on 15r"),
            ("Straits Settlements", "3 cents on 1 anna", "3c on 1a"),
            ("French Morocco", "5 céntimos on 5 centimes", "5c on 5c"),
            ("Eritrea", "5 centesimi on 2 bese", "5c on 2b"),
            ("Portugal", "1$000 (1,000 Reis) on 10 Reis", "1$000 on 10r")
        ] {
            precondition(price(country, reading) == price(country, normalized), reading)
        }
        for value in ["1$00", "1$000 (1,050 réis)", "1,000"] {
            precondition(price("Portugal", value) != "1000r", value)
        }
        precondition(price("Denmark", "27 øre on 1 øre") != price("Denmark", "27o on 1k"))
        do {
            typealias Service = StampVisualMatcher.Service
            var due = StampIdentification(isBackOfBook: true, stampCategory: "Postage Due",
                country: "Italy (Occupation of Austria)", scottNumber: "NJ4", year: "1918",
                variety: "Black surcharge", textOnStamp: "SEGNATASSE 30 CENTESIMI 30 centesimi di corona")
            precondition(Service.recognized(due) == .occupationDue)
            due.country = "Italy (Venezia Giulia Occupation)"
            due.scottNumber = "J4"
            precondition(Service.recognized(due) == .occupationDue)
            due.country = "Italy"
            precondition(Service.recognized(due) == nil)
            due.country = "Italy (Occupation of Austria)"
            due.scottNumber = "NJ4"
            var berlin = StampIdentification(isBackOfBook: false, stampCategory: "Occupation", country: "Germany",
                scottNumber: "574", year: "1948", variety: "BERLIN overprint/surcharge",
                textOnStamp: "Deutsche Post 3 MARK BERLIN 1")
            precondition(Service.recognized(berlin) == .berlin)
            berlin.textOnStamp = "Deutsche Post 3 MARK"
            precondition(Service.recognized(berlin) == nil)
            precondition(!Service.occupationDue.accepts("J4") && !Service.occupationDue.acceptsBase("NJ11a"))
            due.textOnStamp = "SEGNATASSE 30 CENTESIMI VENEZIA"
            precondition(Service.recognized(due) == nil)
            var news = StampIdentification(isBackOfBook: true, stampCategory: "Newspaper", country: "Belgium",
                scottNumber: "P12", variety: "Journaux DAGBLADEN overprint", textOnStamp: "JOURNAUX / DAGBLADEN")
            precondition(Service.recognized(news) == .newspaper)
            news.textOnStamp = "JOURNAUX"
            precondition(Service.recognized(news) == nil)
            var official = StampIdentification(isBackOfBook: true, stampCategory: "Official", country: "Sudan",
                scottNumber: "O9", variety: "Red S.G. overprint", textOnStamp: "SUDAN POSTAGE S.G.")
            precondition(Service.recognized(official) == .official)
            official.textOnStamp = "SUDAN POSTAGE S.G. ARMY"
            precondition(Service.recognized(official) == nil)
            var occupation = StampIdentification(isBackOfBook: true, stampCategory: "Occupation", country: "Hungary",
                scottNumber: "1N3", year: "1919", variety: "Banat Bacska Overprint",
                textOnStamp: "15 FILLÉR MAGYAR Bánát Bácska 1919")
            precondition(Service.recognized(occupation) == .banat)
            precondition(!Service.banat.accepts("10NJ3") && Service.banat.accepts("10N3"))
            occupation.textOnStamp = "15 FILLÉR MAGYAR 1919"
            precondition(Service.recognized(occupation) == nil)
        }
        do {
            typealias Visual = StampVisualMatcher
            let anniversary = "REPUBLIK 30g ÖSTERREICH 26. JUNI 1945 26. JUNI 1946 + 20 g"
            precondition(Visual.datedSupplement("30g+20g", legend: anniversary, year: 1946))
            for bad in ["30g 26 JUNI 1945 26 JULI 1946 + 20g", "30g 26 JUNI 1945 2 JUNI 1946 + 20g",
                        "30g 26 JUNI 1945 26 JUNI 1946 + 2 0g", "30g 26 JUNI 1944 26 JUNI 1946 + 20g",
                        "20g 26 JUNI 1945 26 JUNI 1946 + 30g", anniversary + "?", anniversary + " + 1g"] {
                precondition(!Visual.datedSupplement("30g+20g", legend: bad, year: 1946), bad)
            }
            precondition(Visual.confirmsShillings("1sh", legend: "1s. ONE SHILLING OFFICIAL."))
            for bad in ["1s", "1d ONE SHILLING", "1s TWO SHILLINGS", "1s ONE SHILLING 2s",
                        "1s ONE SHILLING?", "1s ONE SHILLING TWO SHILLINGS"] {
                precondition(!Visual.confirmsShillings("1sh", legend: bad), bad)
            }
            precondition(Visual.priceNumerals("2pa on 10pa", in: "١٠ / 10 PARAS / ٢ پاره"))
            precondition(Visual.priceNumerals("80c", in: "OBOCK 1893-94 POSTES 80c", before: 1943))
            precondition(!Visual.priceNumerals("80c", in: "OBOCK 1893-96 POSTES 80c", before: 1943))
            precondition(!Visual.priceNumerals("80c", in: "OBOCK 1893-94 POSTES 80c", before: 1893))
            precondition(!Visual.priceNumerals("30c on 30c", in: "30 centesimi"))
            for bad in ["10 20", "10 + 2", "2.10", "2/10", "٢ ١٠ ٧", "2? 10", "12 10", "1910 2"] {
                precondition(!Visual.priceNumerals("2pa on 10pa", in: bad), bad)
            }
            precondition(StampCatalog.denomination("1 qind on 2 qind", issuer: "Albania", oldPence: false) == "1q on 2q")
            precondition(StampCatalog.denomination("15 Marka on 5 Marka", issuer: "Estonia", oldPence: false) == "15m on 5m")
            precondition(Visual.priceNumerals("27o on 68o", in: "68 POSTFRIM. ØRE 27 ØRE DANMARK"))
            precondition(!Visual.priceNumerals("27o on 68o", in: "38 POSTFRIM. ØRE 27 ØRE DANMARK"))
            precondition(Visual.permitsDarkSurcharge("5 aurar black surcharge on 35 aurar carmine red"))
            precondition(Visual.permitsDarkSurcharge("5 aurar surcharge on 35 aurar"))
            precondition(!Visual.permitsDarkSurcharge("5 aurar red surcharge on 35 aurar black"))
            precondition(!Visual.permitsDarkSurcharge("black and red surcharge on 35 aurar"))
            precondition(!Visual.permitsDarkSurcharge("black surcharge on 35 aurar with red bars"))
            precondition(SurchargePrint.darkType(Data()) == nil)
            let unverified = StampIdentification(isBackOfBook: true, stampCategory: "Official",
                country: "Nicaragua", scottNumber: "109", denomination: "5 pesos", year: "1898",
                color: "Rose Red", designSubject: "Coat of Arms of Nicaragua", format: "Single",
                perforation: "12", variety: "Blue oval FRANQUEO OFICIAL handstamp",
                textOnStamp: "5 1898 ESTADO DE NICARAGUA CINCO PESOS FRANQUEO OFICIAL")
            var general = unverified
            general.isBackOfBook = false
            general.stampCategory = "General Issues"
            for probe in [unverified, general] {
                let warning = match(probe)
                precondition(warning.fieldRows.compactMap(\.confidence).first?.reason == .uncertainMarking)
            }
            var row = [UInt8](repeating: 0, count: SurchargePrint.byteCount)
            row[0] = SurchargePrint.Kind.overprint.rawValue
            row[1] = 10
            row[2] = 13
            precondition(SurchargePrint(bytes: row)?.overprintInk == nil)
            for i in 3..<15 { row[i] = 0x7b }
            let colored = SurchargePrint(bytes: row)!
            precondition(colored.overprintInk == .red && colored.matchesOverprint(colored))
            row[1] = 14
            row[2] = 17
            precondition(!colored.matchesOverprint(SurchargePrint(bytes: row)!))
            row[1] = 10
            row[2] = 13
            for i in 3..<15 { row[i + 24] = row[i] }
            precondition(SurchargePrint(bytes: row)?.overprintInk == nil)
            for i in 3..<15 { row[i] = 0 }
            let dark = SurchargePrint(bytes: row)!
            precondition(dark.overprintInk == .dark && !dark.matchesOverprint(colored))
            precondition(!StampInk.hasRedLettering(Data()) && SurchargePrint.measureOverprint(Data()) == nil)
        }
        // Mixed amounts and semi-postal donations retain both prices and units.
        for (issuer, reading, catalog) in [
            ("France", "90 Centimes on 1 Franc 05 Centimes", "90c on 1.05 fr"),
            ("Somali Coast", "0.40 franc on 4 centimes", "40c on 4c"),
            ("Austria", "3 Reichsmark", "3m"), ("Austria", "3 RM", "3m"),
            ("Eritrea", "2 Centesimi (on 1 Besa)", "2c on 1b"),
            ("India", "1 Anna (surcharged on 1 Anna 3 Pies)", "1a on 1a3p"),
            ("Russia", "20 + 50 Kopeks (on 1000 Rubles)", "20k + 50k on 1000r"),
            ("Poland", "10 Mk + 30 Mk", "10m + 30m"),
            ("Iran (Persia until 1935)", "10 Rials on 14+6 Rials", "10r on 14r+6r")
        ] {
            precondition(price(issuer, reading) == price(issuer, catalog), reading)
        }
        for (issuer, reading, different) in [
            ("France", "1 franc 5 centimes", "1.50fr"),
            ("Somali Coast", "0.400 franc", "40c"),
            ("India", "1 anna on 1 anna 3 pies", "1a on 1a6p"),
            ("Russia", "20 + 50 Kopeks on 1000 Rubles", "70k on 1000r"),
            ("Poland", "30 marek on 10 marek", "10m + 30m"),
            ("Iran (Persia until 1935)", "10 Rials on 14+6 Rials", "10r on 14r")
        ] {
            precondition(price(issuer, reading) != price(issuer, different), reading)
        }
        for (reading, expected) in [("2/6 (Half a Crown)", true), ("2 Shillings 6 Pence", true),
                                    ("2/9 (Half a Crown)", false), ("2sh16p", false)] {
            let value = StampCatalog.denomination(reading, issuer: "Rhodesia", oldPence: true)
            precondition((value == "2sh6p") == expected)
        }

        for (issuer, reading, catalog) in [
            ("Germany", "250,000 Mark (250 Tausend on 500 Mark)", "250th m on 500m"),
            ("Germany", "8 Tausend Mark on 30 Pfennig", "8th m on 30pf"),
            ("Germany", "8,000 Mark (surcharged on 30 Pfennig)", "8th m on 30pf"),
            ("Bermuda", "1/4 Penny (One Farthing) on 1 Shilling", "1f on 1sh"),
            ("Poland", "45 Heller", "45h"), ("Macau", "10 avos on 12 avos", "10a on 12a"),
            ("Ceylon", "1 cent on 5 cents", "1 on 5c"), ("Pakistan", "6 pies", "6p"),
            ("Cilicia", "20 paras", "20pa"), ("Lebanon", "4 Piastres on 0.25 Piastre", "4p on 25c"),
            ("Eritrea", "10 centesimi (on 1 anna)", "10c on 1a"),
            ("Somaliland Protectorate", "2 Shillings on 2 Rupees", "2sh on 2r"),
            ("French Morocco", "2 Pesetas on 2 Francs", "2p on 2fr"),
            ("Turkey", "1 1/4 Piastres on 50 Para", "1¼ pi on 50pa"),
            ("Egypt", "5 paras on 2 1/2 piastres", "5pa on 2½pi")
        ] {
            precondition(price(issuer, reading) == price(issuer, catalog), reading)
        }
        for (issuer, reading, different) in [
            ("Germany", "8 Mark on 30 Pfennig", "8th m on 30pf"),
            ("Germany", "8.000 Mark", "8m"), ("Germany", "8 million Mark", "8th m"),
            ("Germany", "8,000 Mark (9 Tausend on 30 Pfennig)", "8th m on 30pf"),
            ("Bermuda", "1/2 Penny (One Farthing) on 1 Shilling", "1f on 1sh"),
            ("Macau", "10 annas on 12 annas", "10a on 12a"),
            ("Macau", "10 avos on 12 avos + 2 avos", "10a on 12a"),
            ("Macau", "10a on 12a on 15r", "10a on 12a"),
            ("Eritrea", "10 centesimi on 1 avo", "10c on 1a"),
            ("Turkey", "11/4 Piastres on 50 Paras", "1¼ pi on 50pa"),
            ("Turkey", "2 piastres on 2 piastres", "2pi"),
            ("Egypt", "5 paras on 21/2 piastres", "5pa on 2½pi")
        ] {
            precondition(price(issuer, reading) != price(issuer, different), reading)
        }
        // Compare both amounts, with currency abbreviations scoped to the issuer.
        for (issuer, reading, catalog) in [
            ("Denmark", "27 Øre (surcharged on 5 Kroner)", "27o on 5k"),
            ("Sweden", "10 ore on 2 kronor", "10o on 2k"),
            ("Bahrain", "2 Annas", "2a"), ("Kuwait", "Rs. 2", "2r"),
            ("Kuwait", "75 Naye Paise on 1 Shilling 3 Pence", "75np on 1sh3p"),
            ("Oman (Muscat and Oman)", "4 annas on 4d", "4a on 4p"),
            ("Bahrain", "2 rupees on 2 shillings 6 pence", "2r on 2sh6p"),
            ("Chad", "250F on 500F", "250fr on 500fr"),
            ("Portuguese Guinea", "1/2 Centavo on 5 Réis", "½c on 5r"),
            ("Eritrea", "1 lira on 10 anna", "1l on 10a"),
            ("Haiti", "2.50 Gourdes", "2.50g")
        ] {
            precondition(price(issuer, reading) == price(issuer, catalog), reading)
        }
        for (issuer, reading, different) in [
            ("Bahrain", "2 annas", "2np"),
            ("Kuwait", "75 Naye Paise on 1 Shilling 3 Pence", "75np on 1sh6p"),
            ("Kuwait", "75 Naye Paise on 1 Shilling 3 Pence + 2", "75np on 1sh3p"),
            ("Oman (Muscat and Oman)", "4 Annas on 4d", "4a"),
            ("Jordan", "5 mils", "5f"), ("Eritrea", "1.000 lire", "1l"),
            ("Eritrea", "10 lira on 10 anna", "1l on 10a"),
            ("Denmark", "27 øre on 5 kroner on 2 kroner", "27o on 5k")
        ] {
            precondition(price(issuer, reading) != price(issuer, different), reading)
        }
        for (reading, agrees) in [("2½d (Two Pence Half Penny)", true), ("2½d (Three Pence Half Penny)", false)] {
            let normalized = StampCatalog.denomination(reading, issuer: "Cyprus", oldPence: true)
            precondition((normalized == "2.5d") == agrees)
        }

        precondition(price("Korea", "47 won 5 won") != price("Korea", "47 won on 5 won"))
        precondition(price("Portugal", "3con5c") == price("Portugal", "3c on 5c"))

        // An inferred year must not displace another plausible same-value
        // overprint. This includes incomplete catalog prices on agency issues.
        let similar = StampIdentification(isBackOfBook: false, stampCategory: "General Issues", country: "Bahrain",
            scottNumber: "45", denomination: "2 Annas", year: "1938", color: "Vermilion",
            designSubject: "King George VI", format: "Single", perforation: "13.5 x 14",
            variety: "Overprinted BAHRAIN on India", textOnStamp: "2 AS BAHRAIN INDIA POSTAGE")
        precondition(match(similar).scottNumber == "45")
        precondition(match(similar).scottMatch?.candidates.contains { $0.number == "24" } == true)
        let partial = StampIdentification(isBackOfBook: false, country: "Muscat", scottNumber: "60",
            denomination: "4 Annas on 4d", year: "1953", designSubject: "Queen Elizabeth II", format: "Single",
            variety: "4 Annas surcharge on Great Britain", textOnStamp: "E R / 4 / ANNAS / POSTAGE REVENUE / 4D")
        precondition(match(partial).scottNumber == "60")
        var printed = StampIdentification(variety: "30c surcharge on 10c",
            textOnStamp: "CENTENARIO 1810 1910 30 C. CTVS 10")
        func supports(_ price: String) -> Bool {
            StampVisualMatcher.confirmsSurchargeLegend(price, stamp: printed, issued: 1912)
        }
        precondition(supports("30c on 10c"))
        for extra in [" 10 F", " 1930", " ?", " +"] {
            printed.textOnStamp = "CENTENARIO 1810 1910 30 C. CTVS 10" + extra
            precondition(!supports("30c on 10c"))
        }
        printed.textOnStamp = "CENTENARIO 1810 1915 30 C. CTVS 10"
        precondition(!supports("30c on 10c"))
        printed.textOnStamp = "15 ПЯТНАДЦАТЬ КОП. Р 200 Р."
        printed.variety = "200 on 15 surcharge"
        precondition(supports("200r on 15k"))
        precondition(!supports("200r on 10k"))
        printed.textOnStamp = "15 ДЕСЯТЬ КОП. Р 200 Р."
        precondition(!supports("200r on 15k"))
        printed.textOnStamp = "POSTAGE REVENUE 75 NP 1/3"
        printed.variety = "Surcharged 75 NP"
        precondition(supports("75np on 1sh3p"))
        precondition(!supports("75np on 1sh6p"))
        let olympics = "100F 50F OLYMPIADE 1972 POSTE AERIENNE"
        func event(_ legend: String) -> Bool {
            StampVisualMatcher.confirmsEventValues("50fr on 100fr", legend: legend, variety: "Red surcharge", year: 1972)
        }
        precondition(event("100F / 50F / OLYMPIADE 1972"))
        precondition(event("100 F; 50 F; OLYMPIADE 1972; POSTE AERIENNE"))
        precondition(!event("100F / 50F / 20F / OLYMPIADE 1972"))
        precondition(!event("100F / 1/2 50F / OLYMPIADE 1972"))
        precondition(event(olympics))
        for altered in [olympics + " 30F", olympics + " 1972", "100F 50F", "100F 50F 1971", "100F 50C 1972"] {
            precondition(!event(altered))
        }

        var service = StampIdentification(isBackOfBook: true, stampCategory: "Official", country: "Pakistan",
            scottNumber: "O35", denomination: "6 pies", year: "1954", designSubject: "Kaghan Valley",
            format: "Single", textOnStamp: "PAKISTAN POSTAGE SERVICE")
        precondition(StampVisualMatcher.Service.recognized(service) == .official)
        precondition(StampVisualMatcher.Service.official.accepts("O39a"))
        precondition(!StampVisualMatcher.Service.official.accepts("C39"))
        precondition(!StampVisualMatcher.Service.official.accepts("O39-40"))
        service.scottNumber = "O35a"
        precondition(StampVisualMatcher.Service.recognized(service) == nil)
        service.scottNumber = "C50"
        precondition(StampVisualMatcher.Service.recognized(service) == nil)
        service.stampCategory = "Air Post"
        service.textOnStamp = "POSTE AÉRIENNE"
        precondition(StampVisualMatcher.Service.recognized(service) == .airPost)
        service.variety = "Possible inverted surcharge"
        precondition(StampVisualMatcher.Service.recognized(service) == nil)


        // Back-of-book retrieval needs both the service prefix and the stamp's markings.
        do {
            typealias Service = StampVisualMatcher.Service
            for (category, number, legend, expected) in [
                ("Parcel Post", "Q7", "COLIS POSTAUX", Service.parcelPost),
                ("Postage Due", "J11", "PORTEADO", .postageDue),
                ("Postage Due", "J11", "POSTES OTTOMANES تاقسه پولی", .postageDue),
                ("Semi-Postal", "B17", "20 + 10", .semiPostal),
                ("Air Post", "C8", "پست هوائی", .airPost)
            ] {
                var marked = StampIdentification(isBackOfBook: true, stampCategory: category, scottNumber: number,
                    denomination: "20+10", textOnStamp: legend)
                precondition(Service.recognized(marked) == expected)
                marked.variety = "Possible inverted surcharge"
                precondition(Service.recognized(marked) == nil)
                marked.variety = ""
                marked.scottNumber = "CB1"
                precondition(Service.recognized(marked) == nil)
                marked.scottNumber = number
                marked.textOnStamp = "POSTAGE"
                precondition(Service.recognized(marked) == nil)
            }
            var os = StampIdentification(isBackOfBook: true, stampCategory: "Official", country: "Australia",
                scottNumber: "O4", variety: "O S overprint", textOnStamp: "O S AUSTRALIA POSTAGE")
            precondition(Service.recognized(os) == .official)
            os.textOnStamp = "AUSTRALIA POSTAGE"
            precondition(Service.recognized(os) == nil)
            var zone = StampIdentification(isBackOfBook: false, stampCategory: "Occupation", country: "Germany (Berlin)",
                scottNumber: "9N12", denomination: "50 pf", year: "1949", format: "Single",
                variety: "Red BERLIN overprint", textOnStamp: "50 Pf DEUTSCHE POST BERLIN")
            precondition(Service.requiresRestriction(zone) && Service.recognized(zone) == .berlin)
            precondition(!Service.berlin.accepts("1N12") && !Service.berlin.accepts("9NJ12"))
            precondition(Service.berlin.accepts("9N12a") && !Service.berlin.acceptsBase("9N12a"))
            zone.textOnStamp = "DEUTSCHE POST"
            precondition(Service.recognized(zone) == nil && match(zone).scottMatch == nil)
            zone.scottNumber = "432"
            precondition(!Service.requiresRestriction(zone))
            zone = StampIdentification(isBackOfBook: true, stampCategory: "Occupation", country: "Hungary",
                scottNumber: "1N9", year: "1919", variety: "Baranya overprint", textOnStamp: "1919 BARANYA MAGYAR")
            precondition(Service.recognized(zone) == .baranya)
            precondition(Service.baranya.accepts("7N8") && Service.baranya.accepts("8N3"))
            precondition(!Service.baranya.accepts("1N9") && !Service.baranya.accepts("7NB1"))
            zone.scottNumber = "1NJ7"
            precondition(Service.recognized(zone) == nil)
        }

        do {
            var reading = StampIdentification(variety: "Zestig Cent surcharge on 30c", textOnStamp: "ZESTIG CENT 30 Ct. NEDERLAND")
            func readPrice(_ price: String) -> Bool {
                StampVisualMatcher.confirmsSurchargeLegend(price, stamp: reading, issued: 1920)
            }
            precondition(readPrice("60c on 30c"))
            precondition(!readPrice("70c on 30c") && !readPrice("60c on 20c"))
            reading.textOnStamp += " 10CT"
            precondition(!readPrice("60c on 30c"))
            reading = StampIdentification(variety: "40 c. surcharge on 4.50 escudos", textOnStamp: "ESC. 4$50 40 C.")
            precondition(readPrice("40c on 4.5e"))
            precondition(!readPrice("40c on 4.05e") && !readPrice("40c on 4.5fr"))
            for extra in [" ?", " 20 C.", " 4$50"] {
                reading.textOnStamp = "ESC. 4$50 40 C." + extra
                precondition(!readPrice("40c on 4.5e"))
            }
            precondition(StampVisualMatcher.printedPrice("2r", legend: "SERVICE / 2 RS"))
            for invalid in ["12 RS", "2 RS 3", "2.0 RS", "2 RS ?", "2 RS 2 RS", "2 ANNAS"] {
                precondition(!StampVisualMatcher.printedPrice("2r", legend: invalid))
            }
            precondition(StampVisualMatcher.printedPrice("20f", legend: "20 FILLÉR 20 1919", year: 1919))
            precondition(!StampVisualMatcher.printedPrice("20f", legend: "20 FILLÉR 20 1918", year: 1919))
            let annual = "OCTOBER 24 1955 ๒๔ POSTAGE 25 ST ๒๕"
            precondition(StampVisualMatcher.annualLegend(annual, amount: 25, year: 1955))
            for extra in [" 1954", " 1955", " 55c", " ๒๖"] {
                precondition(!StampVisualMatcher.annualLegend(annual + extra, amount: 25, year: 1955))
            }
        }


        let francPair = "50fr on 100fr"
        let datedLegend = "POSTE AÉRIENNE / 100 F / 50F / 8-11 Juin 1970"
        precondition(StampVisualMatcher.confirmsDatedValues(francPair, legend: datedLegend,
                                                            variety: "Red 50 F surcharge", year: 1970))
        for altered in [datedLegend + " / 15 F", datedLegend + "?", "POSTE AÉRIENNE / 50F / 100F",
                        "100F / 50F / 11 Juin 1971", "100F / 50F / 11 Juin 1970 5 F", "100F / 100F / Juin 1970"] {
            precondition(!StampVisualMatcher.confirmsDatedValues(francPair, legend: altered,
                                                                 variety: "Red surcharge", year: 1970))
        }
        precondition(!StampVisualMatcher.confirmsDatedValues(francPair, legend: datedLegend,
                                                             variety: "Red 55 F surcharge", year: 1970))

        // Normalize complete units for lookup only. The collector's original wording must survive.
        let currencies = [
            ("Sudan", "3 Millièmes", "1898", "Camel Post", "11"),
            ("Egypt", "100 milliemes", "1914", "Rock Temple of Abu Simbel", "58"),
            ("Nepal", "8 paisa", "1956", "Ceremonial Arch and Elephant", "86"),
            ("Indonesia", "30 Rupiah", "1968", "Butterfly dancer", "739"),
            ("Indonesia", "Rp. 30", "1968", "Butterfly dancer", "739"),
            ("Ceylon", "5 cents (on 15 cents)", "1890", "Victoria", "152"),
            ("Ceylon", "5c (surcharged on 15c)", "1890", "Victoria", "152"),
            ("India", "1 naya paisa", "1957", "Map of India", "275"),
            ("Iran (Persia)", "1 kran", "1911", "Shah Ahmed", "491"),
            ("South Africa", "5 shillings", "1913", "George V", "14"),
            ("South Africa", "R1", "1961", "Sable antelope", "253"),
            ("Austria", "6 kreuzer", "1850", "Coat of Arms", "4"),
            ("Cuba", "20 centavos de peso", "1894", "Alfonzo XIII", "152")
        ]
        for (issuer, amount, year, design, number) in currencies {
            let input = StampIdentification(country: issuer, denomination: amount, year: year, designSubject: design)
            let output = match(input)
            precondition(output.denomination == amount && output.country == issuer)
            precondition(output.scottMatch?.candidates.contains(where: { $0.number == number }) == true,
                         issuer + " " + amount)
        }
        for value in ["30 sen", "30 rupees", "30 rupiah + 5", "30 rupiah on 5 rupiah", "Rp. 30.000"] {
            precondition(!choices("Indonesia", value, "1968", "Butterfly dancer").contains("739"))
        }
        for value in ["R1.000", "1.000 rand", "R1,000"] {
            precondition(!choices("South Africa", value, "1961", "Sable antelope").contains("253"))
        }
        for value in ["Rs. 1.000", "₹1.000"] {
            precondition(!choices("India", value, "1882", "Victoria").contains("46"))
        }
        for value in ["15c", "5 cents", "5c (on 10c)", "5c (on 15c + 3c)", "15c (on 5c)"] {
            precondition(!choices("Ceylon", value, "1890", "Victoria").contains("152"))
        }
        precondition(!choices("India", "1 paisa", "1957", "Map of India").contains("275"))
        precondition(!choices("Nepal", "8 rupees", "1956", "Ceremonial Arch and Elephant").contains("86"))
        precondition(!choices("Sudan", "3 piastres", "1898", "Camel Post").contains("11"))

        // Prefer a matching inscription for review, without inferring a printing from the language.
        var wagon = StampIdentification(country: "South Africa", scottNumber: "39", denomination: "5 shillings",
            year: "1927", designSubject: "Ox wagon", format: "Single")
        wagon.isBackOfBook = false
        wagon.textOnStamp = "SOUTH AFRICA 5/- POSTAGE"
        wagon.variety = "English inscription"
        precondition(match(wagon).scottMatch?.candidates.first?.number == "31a")
        precondition(match(wagon).scottNumber == "39")
        wagon.variety = "Possible English inscription"
        precondition(match(wagon).scottMatch?.candidates.first?.number == "31")
        var mosque = StampIdentification(country: "Pakistan", scottNumber: "O17", denomination: "1 anna",
            year: "1948", designSubject: "Badshahi Mosque Lahore", format: "Single")
        mosque.isBackOfBook = true
        mosque.stampCategory = "Official"
        mosque.textOnStamp = "1 ANNA SERVICE PAKISTAN POSTAGE"
        mosque.variety = "Black SERVICE overprint"
        precondition(match(mosque).scottNumber == "O17")
        precondition(match(mosque).scottMatch?.candidates.first?.number == "O46")
        mosque.textOnStamp = "1 ANNA PAKISTAN POSTAGE"
        precondition(match(mosque).scottMatch?.candidates.first?.number == "68")

        // A unit can change meaning across countries. Keep the original catalog divisions distinct.
        for (issuer, value, year, design, wanted) in [
            ("Magyarország", "4 Ft", "1986", "Franz Liszt", "3003"),
            ("Magyar Posta", "60 fillér", "1954", "Lenin and Stalin", "1074"),
            ("Hungary", "1 pengő", "1926", "Madonna and Child", "415"),
            ("România", "1,60 lei", "1965", "Small-bore rifle", "1752"),
            ("Poșta Română", "55 bani", "1963", "Bee over mountains", "1585"),
            ("Poste Italiane", "CENT. VENTICINQUE", "1879", "King Humbert", "48"),
            ("Italia", "L. 800", "1999", "Women in Art", "2243"),
            ("Città del Vaticano", "2 lire", "1929", "Pope Pius", "10"),
            ("Polska", "3,90 zł", "2024", "Butterflies", "4720"),
            ("Česká republika", "9 Kč", "2001", "First Stamp of the Millennium", "3138"),
            ("Sverige", "30 öre", "1954", "King Gustaf", "458"),
            ("Danmark", "60 øre", "1960", "Nursing Mother", "378"),
            ("България", "25 стотинки", "1881", "Lion", "10"),
            ("Ελλάς", "1 drachma", "1896", "Panathenaic Stadium", "125"),
            ("Türkiye", "85 kuruş", "2009", "Faience mosque lamp", "3161")
        ] {
            precondition(choices(issuer, value, year, design).contains(wanted), issuer + " " + value)
        }
        let unitFirst = StampIdentification(country: "Italy", denomination: "25", year: "1879",
            designSubject: "King Humbert", format: "Single", textOnStamp: "POSTE ITALIANE CENT. VENTICINQUE")
        precondition(match(unitFirst).scottMatch?.candidates.contains { $0.number == "48" } == true)
        precondition(!choices("Hungary", "4 fillér", "1986", "Franz Liszt").contains("3003"))
        precondition(!choices("Romania", "55 lei", "1963", "Bee over mountains").contains("1585"))
        precondition(!choices("Italy", "L. 800 + 10", "1999", "Women in Art").contains("2243"))
        precondition(!choices("Romanian Offices in Turkey", "55 bani", "1963", "Bee over mountains").contains("1585"))

        // Local units and issuer names must resolve to the same catalog entries.
        precondition(choices("Deutschland", "30 Reichspfennig", "1920", "Mason rebuilding").contains("108"))
        precondition(choices("Belgique", "65 centimes", "1920", "Town Hall at Termonde").contains("139"))
        precondition(choices("México", "10 centavos", "1921", "Meeting of Iturbide and Guerrero").contains("632"))
        precondition(choices("Brasil", "CINQUENTA RÉIS", "1920", "Industry").contains("221"))
        precondition(choices("Portugal", "5$00", "1978", "Carrier pigeon").contains("1405"))
        precondition(choices("España", "10 pesetas", "1962", "Mercury").contains("1110"))
        precondition(choices("Helvetia", "2½ Rappen", "1850", "Posthorn").contains("2"))
        for value in ["22 centavos", "0.22 Brazilian real", "R$ 0,22"] {
            precondition(choices("Brazil", value, "1998", "Alexandrite").contains("2660"))
        }
        for value in ["0.22 réis", "22 centavos on 5 réis", "22 centavos + 5 centavos"] {
            precondition(!choices("Brazil", value, "1998", "Alexandrite").contains("2660"))
        }
        var bare = StampIdentification(country: "Argentina", denomination: "15", year: "1867",
            designSubject: "Rivadavia", format: "Single", textOnStamp: "REPUBLICA ARGENTINA QUINCE CENTAVOS")
        precondition(match(bare).scottMatch?.candidates.contains { $0.number == "16" } == true)
        for conflict in ["QUINCE CENTAVOS SOBRE 20 CENTAVOS", "VEINTE CENTAVOS", "15 CENTAVOS + 5 CENTAVOS"] {
            bare.textOnStamp = conflict
            precondition(match(bare).scottMatch?.candidates.contains { $0.number == "16" } != true)
        }
        precondition(choices("Portuguese India", "5 escudos", "1978", "Carrier pigeon").isEmpty)
        precondition(choices("German Offices in China", "30 pfennig", "1920", "Mason rebuilding").isEmpty)

        // Localized amounts must match without stripping surcharges or grouping commas.
        var flag = StampIdentification(country: "India", scottNumber: "200", denomination: "3½ Annas",
            year: "1947", designSubject: "Indian National Flag", format: "Single", textOnStamp: "15 AUG 1947 INDIA")
        for value in ["3½ Annas", "3 1/2 annas", "3,5a", "3.50 as.", "3½ AS."] {
            flag.denomination = value
            let result = match(flag)
            precondition(result.scottNumber == "201" && result.denomination == value)
        }
        for value in ["3,500a", "3½ annas + 1 anna", "3½ annas on 2a", "3½ annas (5a)", "3½ rupees"] {
            flag.denomination = value
            precondition(match(flag).scottNumber == "200")
        }
        precondition(choices("India", "3 1/2 annas", "1948", "Mahatma Gandhi").contains("204"))

        // A missing catalog date needs more evidence than a shared subject.
        var satellite = StampIdentification(country: "Soviet Union", scottNumber: "2024",
            denomination: "20 Kopeks", year: "1957", color: "Rose Red and Black",
            designSubject: "Sputnik 2 and a symbolic figure", format: "Single", perforation: "12",
            textOnStamp: "ПОЧТА СССР 20 к 1957")
        for issuer in ["USSR", "U.S.S.R.", "Soviet Union", "СССР", "Union of Soviet Socialist Republics"] {
            satellite.country = issuer
            for value in ["20 kopecks", "20 к", "20k", "20 Kopeks", "20 kop."] {
                satellite.denomination = value
                let result = match(satellite)
                precondition(result.country == issuer && result.scottNumber == "2032")
            }
        }
        var uncertainSatellite = satellite
        uncertainSatellite.country = "Soviet Union Occupation"
        precondition(match(uncertainSatellite).scottMatch == nil)
        uncertainSatellite = satellite
        uncertainSatellite.designSubject = "Sputnik 3 and a symbolic figure"
        precondition(match(uncertainSatellite).scottNumber == satellite.scottNumber)
        uncertainSatellite = satellite
        uncertainSatellite.color = "Blue"
        precondition(match(uncertainSatellite).scottNumber == satellite.scottNumber)
        uncertainSatellite = satellite
        uncertainSatellite.scottNumber = "1963" // also 20k
        precondition(match(uncertainSatellite).scottNumber == "1963")
        uncertainSatellite = satellite
        uncertainSatellite.textOnStamp = "ПОЧТА СССР 1957"
        precondition(match(uncertainSatellite).scottNumber == satellite.scottNumber)

        var flowers = StampIdentification(country: "Austria", scottNumber: "518", denomination: "12 Groschen",
            year: "1948", color: "Dark Green", designSubject: "Vase of Roses and Zodiac Signs",
            format: "Single", perforation: "14 x 13.5", textOnStamp: "ÖSTERREICH 12")
        precondition(match(flowers).scottNumber == "388")
        flowers.textOnStamp = "ÖSTERREICH 12 1948"
        precondition(match(flowers).scottNumber == "518")
        flowers.textOnStamp = "ÖSTERREICH 12"
        flowers.scottNumber = "491" // also 12g
        precondition(match(flowers).scottNumber == "491")
        precondition(choices("Austria", "24 Groschen", "1937", "Rose and Signs of the Zodiac").contains("389"))

        // A better text match alone cannot distinguish color varieties.
        let freedom = StampIdentification(country: "United States", scottNumber: "573", denomination: "5 Dollars",
            year: "1923", color: "Carmine and Blue", designSubject: "Head of Freedom (Statue of Freedom)",
            format: "Single", perforation: "11", textOnStamp: "UNITED STATES POSTAGE 5 AMERICA DOLLARS 5")
        let review = match(freedom)
        precondition(review.scottNumber == "573" && review.scottMatch?.recommendedNumber == nil)
        precondition(Set(review.scottMatch?.candidates.map(\.number) ?? []).isSuperset(of: ["573", "573a"]))

        // Only correct within the Official class when the overprint is read.
        var transport = StampIdentification(isBackOfBook: true, stampCategory: "Official", country: "New Zealand",
            scottNumber: "O81", denomination: "4d (4 Pence)", year: "1940",
            designSubject: "The Progress of Transport", format: "Single",
            textOnStamp: "4D Official THE PROGRESS OF TRANSPORT 1940")
        precondition(match(transport).scottNumber == "O82")
        transport.textOnStamp = "4D THE PROGRESS OF TRANSPORT 1940"
        precondition(match(transport).scottNumber == "O81")
        transport.textOnStamp = "4D Official THE PROGRESS OF TRANSPORT 1940"
        transport.scottNumber = "235"
        precondition(match(transport).scottNumber == "235")

        // Only a real, single reverse photo can provide positive physical evidence.
        func resolveBack(_ stamp: StampIdentification) -> StampIdentification {
            StampCatalog.resolve([stamp], front: nil, hasReverse: true)[0]
        }
        func observation(_ key: String, _ value: String, _ confidence: String = "high") throws -> ReverseEvidence? {
            let json = try JSONSerialization.data(withJSONObject: [
                "reverse_evidence": [key: ["value": value, "confidence": confidence]]
            ])
            return try JSONDecoder().decode(StampIdentification.self, from: json).reverseEvidence
        }
        // Hinge condition is an observation about the photographed copy.
        // A clean result is useful even when there is no condition issue.
        do {
            let original = StampIdentification(scottNumber: "68", gumType: "Water-Activated")
            var draft = original
            draft.gumType = "PVA"
            for condition in HingeCondition.allCases {
                var back = StampIdentification(scottNumber: "96", gumType: "Other")
                back.reverseEvidence = try observation("hinge_condition", condition.rawValue)
                back.hingeCondition = HingeCondition(assessment: back.reverseEvidence?.hingeCondition)
                draft.applyBackCheck(back, original: original)
                precondition(draft.hingeCondition == condition && draft.scottNumber == "68" && draft.gumType == "PVA")
                let saved = try JSONDecoder().decode(StampIdentification.self, from: JSONEncoder().encode(draft))
                precondition(saved.hingeCondition == condition && saved.reverseEvidence == nil)
            }
            for value in ["Never Hinged", "No Gum"] {
                let uncertain = try observation("hinge_condition", value, "low")
                precondition(HingeCondition(assessment: uncertain?.hingeCondition) == .unclear)
            }
            let guess = try observation("hinge_condition", "Possibly hinged")
            precondition(HingeCondition(assessment: guess?.hingeCondition) == .unclear)
            precondition(HingeCondition(assessment: nil) == .unclear && original.hingeCondition == nil)
            print("Reverse hinge and gum checks passed")
        }
        var washington = StampIdentification(country: "United States", scottNumber: "68", denomination: "10c",
            year: "1861", designSubject: "George Washington", format: "Single", perforation: "12")
        let baseline = match(washington)
        washington.reverseEvidence = try observation("grill", "F")
        precondition(match(washington).scottMatch == baseline.scottMatch)
        let withBack = resolveBack(washington)
        precondition(withBack.scottNumber == "96" && withBack.scottMatch?.originalNumber == "68")
        precondition(StampCatalog.resolve([washington, washington], front: nil, hasReverse: true)
            .allSatisfy { $0.scottMatch == baseline.scottMatch })
        let persisted = try JSONEncoder().encode(withBack)
        let reloaded = try JSONDecoder().decode(StampIdentification.self, from: persisted)
        precondition(reloaded.reverseEvidence == nil && reloaded.scottNumber == "96")
        washington.reverseEvidence = try observation("grill", "E Grill")
        precondition(resolveBack(washington).scottNumber == "89")
        washington.perforation = "Imperforate"
        precondition(resolveBack(washington).scottNumber == "68")
        washington.perforation = "12"
        washington.reverseEvidence = try observation("grill", "E Grill", "low")
        precondition(resolveBack(washington).scottMatch == baseline.scottMatch)
        for guess in ["", "F?", "F or E", "possibly F", "no grill", "unknown"] {
            washington.reverseEvidence = try observation("grill", guess)
            precondition(resolveBack(washington).scottMatch == baseline.scottMatch)
        }
        let malformed = Data(#"{"reverse_evidence":{"grill":"D"},"scott_number":"68"}"#.utf8)
        let decoded = try JSONDecoder().decode(StampIdentification.self, from: malformed)
        precondition(decoded.reverseEvidence == nil && decoded.scottNumber == "68")
        var sherman = StampIdentification(country: "United States", scottNumber: "257", denomination: "8c",
            year: "1895", designSubject: "William Sherman", format: "Single", perforation: "12")
        sherman.reverseEvidence = try observation("watermark", "Double-line USPS")
        precondition(resolveBack(sherman).scottNumber == "272")
        sherman.reverseEvidence = try observation("watermark", "Unwatermarked")
        precondition(resolveBack(sherman).scottMatch == match(sherman).scottMatch)
        var threeCent = StampIdentification(country: "United States", scottNumber: "65", denomination: "3c",
            year: "1861", designSubject: "George Washington", format: "Single", perforation: "12")
        threeCent.reverseEvidence = try observation("paper", "laid paper")
        let laid = resolveBack(threeCent)
        precondition(laid.scottNumber == "65" && laid.scottMatch?.candidates.first?.number == "65b")
        threeCent.reverseEvidence = try observation("printing", "printed on both sides")
        precondition(resolveBack(threeCent).scottMatch?.candidates.first?.number == "65e")
        threeCent.reverseEvidence = try observation("grill", "D")
        precondition(resolveBack(threeCent).scottNumber == "85")
        threeCent.format = "Block of 4"
        precondition(resolveBack(threeCent).scottMatch == match(threeCent).scottMatch)

        // Match local denominations without rewriting the collector's display fields.
        var kiri = StampIdentification(country: "Nippon", scottNumber: "53", denomination: "2 sen",
            year: "1875", designSubject: "Branches of Kiri Tree Tied with Ribbon", format: "Single")
        for amount in ["2 sen", "２銭", "2錢", "2s"] {
            kiri.denomination = amount
            let k = match(kiri)
            precondition(k.scottNumber == "54" && k.country == kiri.country && k.denomination == amount)
        }
        for amount in ["2 yen", "2 sen on 5 sen", "2 sen + 1 sen"] {
            kiri.denomination = amount
            precondition(match(kiri).scottNumber == "53")
        }
        var moon = StampIdentification(country: "Japan", denomination: "8円", year: "1949",
            designSubject: "Moon and Geese by Hiroshige", format: "Single")
        for amount in ["8円", "￥８", "8 yen"] {
            moon.denomination = amount
            precondition(match(moon).scottNumber == "479")
        }
        var book = StampIdentification(country: "South Korea", denomination: "10 won", year: "1970",
            designSubject: "Education Year, Emblem and Book", format: "Single")
        for issuer in ["South Korea", "대한민국", "Republic of Korea", "Republic of Korea (South Korea)"] {
            book.country = issuer
            for amount in ["10 won", "₩10", "10원", "10wn"] {
                book.denomination = amount
                precondition(match(book).scottNumber == "700")
            }
        }
        book.country = "Korea"
        precondition(match(book).scottMatch == nil)
        book.textOnStamp = "대한민국우표"
        precondition(match(book).scottNumber == "700")
        book.country = "Japanese Offices in Korea"
        precondition(match(book).scottNumber == nil)
        var gate = StampIdentification(country: "DPRK", denomination: "10 chon", year: "1963",
            designSubject: "Pothong Gate, Pyongyang", format: "Single")
        for issuer in ["DPRK", "North Korea", "Democratic People's Republic of Korea"] {
            gate.country = issuer
            for unit in ["10 chon", "10 cheon", "10 jeon"] {
                gate.denomination = unit
                precondition(match(gate).scottNumber == "479")
            }
        }
        var prc = StampIdentification(country: "People’s Republic of China", scottNumber: "3009",
            denomination: "80 fen", year: "2000", designSubject: "Dragon", format: "Single",
            textOnStamp: "中国邮政 2000 （２－１）T")
        for issuer in ["China", "PRC", "People's Republic of China (PRC)", "People’s Republic of China",
                       "China (People's Republic of China)"] {
            prc.country = issuer
            for amount in ["80 fen", "80分", "0.80元", "80f"] {
                prc.denomination = amount
                precondition(match(prc).scottNumber == "3000")
            }
        }
        for marks in ["", "2000 (2-2)", "(2-1) (2-2)", "(1-2)", "2000-2001", "(1949-2000)"] {
            prc.textOnStamp = marks
            precondition(match(prc).scottNumber == "3009")
        }
        prc.country = "China"
        precondition(match(prc).scottMatch == nil)
        var plum = StampIdentification(country: "Taiwan", denomination: "NT$16", year: "1988",
            designSubject: "Plum Blossoms", format: "Single")
        precondition(match(plum).scottNumber == "2500")
        plum.country = "China (Republic of China)"
        precondition(match(plum).scottNumber == "2500")
        plum.country = "Taiwan"
        plum.year = "1949"
        precondition(match(plum).scottNumber == nil)
        var sparse = StampIdentification(country: "North Korea", scottNumber: "999",
            denomination: "20원", year: "1952", format: "Single")
        let list = match(sparse)
        precondition(list.scottMatch?.candidates.map(\.number) == ["49", "54"])
        precondition(list.scottNumber == "999" && list.scottMatch?.recommendedNumber == nil)
        sparse.color = "Blue"
        let filtered = match(sparse)
        precondition(filtered.scottMatch?.candidates.map(\.number) == ["54"] && filtered.scottNumber == "999")
        sparse.variety = "Surcharge"
        precondition(match(sparse).scottMatch == nil)
        sparse.variety = ""
        sparse.format = "Pair"
        precondition(match(sparse).scottMatch == nil)
        let crowded = StampIdentification(country: "South Korea", denomination: "80 won",
            year: "1987", format: "Single")
        precondition(match(crowded).scottMatch == nil)

        // A later year of a listed range qualifies for review, never for a silent change.
        var ranged = StampIdentification(country: "North Korea", scottNumber: "999", denomination: "90 chon",
            year: "1963", format: "Single")
        for year in ["1961", "1963", "1965"] {
            ranged.year = year
            let result = match(ranged)
            precondition(result.scottNumber == "999" && result.scottMatch?.recommendedNumber == nil)
            precondition(result.scottMatch?.candidates.map(\.number) == ["314"])
        }
        ranged.year = "1966"
        precondition(match(ranged).scottMatch?.candidates.map(\.number).contains("314") != true)
        let competing = StampIdentification(country: "South Korea", scottNumber: "999", denomination: "20 hwan",
            year: "1955", color: "Blue", format: "Single", perforation: "12.5")
        let manual = match(competing)
        precondition(manual.scottNumber == "999" && manual.scottMatch?.recommendedNumber == nil)
        precondition(Set(manual.scottMatch?.candidates.map(\.number) ?? []).isSuperset(of: ["211", "225"]))

        // Verify the shipping index without enabling it for the text-only fixtures above.
        let resources = URL(fileURLWithPath: directory).deletingLastPathComponent()
        let visualFile = resources.appendingPathComponent("StampVisual.idx")
        let databaseFile = resources.appendingPathComponent("cerveau.db")
        let detailsFile = resources.appendingPathComponent("StampAppearance.idx")
        let catalog = StampVisualIndex(index: visualFile, catalog: databaseFile, appearance: detailsFile)
        precondition(catalog?.hasAppearance == true)
        let surchargeFile = resources.appendingPathComponent("StampSurcharge.idx")
        let withSurcharges = StampVisualIndex(index: visualFile, catalog: databaseFile, appearance: detailsFile,
                                      surcharges: surchargeFile)
        let stale = StampVisualIndex(index: visualFile, catalog: databaseFile, surcharges: detailsFile)
        precondition(withSurcharges != nil && stale != nil && stale?.surcharge(for: 0) == nil)
        let extra = try Data(contentsOf: surchargeFile)
        precondition(extra.count >= 72 + 2 * (4 + SurchargePrint.byteCount))
        let key = extra.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 72, as: UInt32.self) }
        precondition(withSurcharges?.surcharge(for: key) != nil && catalog?.surcharge(for: key) == nil)
        precondition(stale?.surcharge(for: key) == nil && withSurcharges?.surcharge(for: .max) == nil)
        let red = "1.75fr on 1.5fr"
        let spacedPrice = "50c on 1.25fr"
        precondition(StampVisualMatcher.confirmsSpacedValues(spacedPrice, legend: "PASTEUR / 1F 25 / 50c",
                                                             variety: "50c on 1f25 surcharge"))
        for legend in ["PASTEUR / 1F 35 / 50c", "PASTEUR / 1F 25 / 50c / 10c", "PASTEUR / 1F 25 / 50c?"] {
            precondition(!StampVisualMatcher.confirmsSpacedValues(spacedPrice, legend: legend, variety: "surcharge"))
        }
        precondition(StampVisualMatcher.writtenPrice("1sh", legend: "POST / ONE SHILLING"))
        precondition(!StampVisualMatcher.writtenPrice("1sh", legend: "ONE SHILLING / TWO PENCE"))
        precondition(StampVisualMatcher.writtenPrice("1p", legend: "POSTES / UNE PIASTRE / SOUDAN"))
        precondition(!StampVisualMatcher.writtenPrice("2p", legend: "POSTES / UNE PIASTRE / SOUDAN"))
        precondition(!StampVisualMatcher.writtenPrice("1p", legend: "UNE PIASTRE / 2"))
        precondition(StampVisualMatcher.confirmsValues(red, legend: "POSTES 1f75 1F.50"))
        precondition(StampVisualMatcher.confirmsValues("10c on 1a", legend: "1 ANNA 1 BENADIR C. 10"))
        for legend in ["1f75", "1f75 1f50?", "1f75 1f25", "1f75 11f50", "1f75 1f50 + 2",
                       "1f75 1f50 1f75", "1f75 or 1f50", "1f75 1f50 1935"] {
            precondition(!StampVisualMatcher.confirmsValues(red, legend: legend))
        }
        precondition(!StampVisualMatcher.confirmsValues("10c on 1a", legend: "1 ANNA 1 C. 100"))
        precondition(!StampVisualMatcher.confirmsValues("10c on 1a", legend: "1 ANNA C. 10", variety: "25 surcharge"))
        precondition(!StampVisualMatcher.confirmsValues("5c on 10c on 1a", legend: "5c 10c 1 ANNA"))

        let fallback = StampVisualIndex(index: visualFile, catalog: databaseFile, appearance: frontURL)
        precondition(fallback?.hasAppearance == false)
        precondition(catalog != nil && catalog?.fingerprints(for: 0) == nil)
        precondition(StampVisualIndex(index: visualFile, catalog: frontURL) == nil)
        precondition(StampVisualIndex(index: frontURL, catalog: databaseFile) == nil)
        precondition(StampVisualIndex.bundled == nil)
        precondition(StampVisualMatcher.Search(front: Data([1, 2, 3])) == nil)

        // Test the visual decision independently of Vision and the catalog photographs.
        // The two comparisons may prefer different gauges, but both must
        // clearly favor the same design over every unrelated photograph.
        do {
            typealias Visual = StampVisualMatcher
            func picture(_ key: UInt32, _ number: String, _ perf: String, _ vision: Int, _ lines: Int,
                         title: String = "Leadbeater's opossum", variety: String = "") -> Visual.Score {
                let item = ScottMatch.Candidate(number: number, description: title, year: "1982",
                                                denomination: "50c", perforation: perf)
                return .init(entry: .init(key: key, candidate: item, year: 1982, variety: variety),
                             vision: vision, lines: lines)
            }
            let base = picture(1, "42", "12", 72, 87)
            let sibling = picture(2, "42a", "14", 76, 73)
            let other = picture(3, "43", "12", 125, 165)
            func grouped(_ rows: [Visual.Score], _ incompatible: UInt32? = nil) -> ScottMatch? {
                Visual.perforationFamily(rows, entries: rows.map(\.entry), stamp: possum, text: nil, conflictingOriginal: true) {
                    $0.key == incompatible
                }
            }
            precondition(grouped([sibling, other, base])?.recommendedNumber == "42")
            let unpictured = picture(4, "44", "13", 0, 0).entry
            let pool = [sibling.entry, other.entry, base.entry, unpictured]
            precondition(Visual.perforationFamily([sibling, other, base], entries: pool, stamp: possum,
                text: nil, conflictingOriginal: true, incompatible: { _ in false }) == nil)
            precondition(grouped([base, sibling]) == nil)
            precondition(grouped([other, sibling]) == nil)
            precondition(grouped([base, sibling, other], 2) == nil)
            precondition(grouped([base, sibling, picture(3, "43", "12", 74, 120)]) == nil)
            precondition(grouped([base, sibling, picture(3, "43", "12", 128, 70)]) == nil)
            precondition(grouped([base, other, picture(2, "420a", "14", 76, 73)]) == nil)
            precondition(grouped([base, other, picture(2, "42a", "12", 76, 73)]) == nil)
            precondition(grouped([base, other, picture(2, "42a", "14", 76, 73, title: "Other design")]) == nil)
            precondition(grouped([base, other, picture(2, "42a", "14", 76, 73, variety: "Ovpt.")]) == nil)
            let coded = picture(1, "42", "12", 72, 87, variety: "A123b")
            precondition(grouped([coded, sibling, other])?.recommendedNumber == "42")
            for code in ["A124b", "A123b overprinted", "Type II", "Souvenir Sheet", "Inverted"] {
                precondition(grouped([coded, other, picture(2, "42a", "14", 76, 73, variety: code)]) == nil)
            }
        }
        func score(_ id: UInt32, _ year: Int, _ vision: Int, _ lines: Int) -> StampVisualMatcher.Score {
            let stamp = ScottMatch.Candidate(number: String(id), description: "", year: String(year),
                                              denomination: "10", perforation: "")
            return .init(entry: .init(key: id, candidate: stamp, year: year), vision: vision, lines: lines)
        }
        let distant = score(1, 1901, 100, 95)
        let near = score(2, 1920, 145, 144)
        let winner = StampVisualMatcher.choose([near, distant], year: 1920, hasFace: true)
        precondition(winner?.entry.key == 1 && winner?.automatic == true)
        let close = score(3, 1901, 101, 96)
        precondition(StampVisualMatcher.choose([close, distant], year: 1901, hasFace: true)?.automatic == false)
        precondition(StampVisualMatcher.choose([distant], year: 1901, hasFace: true)?.automatic == false)
        precondition(StampVisualMatcher.choose([score(4, 1901, 200, 180)], year: 1901, hasFace: true) == nil)
        precondition(StampVisualMatcher.choose([], year: nil, hasFace: false) == nil)

        // Two conflicting image comparisons cannot overrule a corroborated text choice.
        let split = [score(1, 1900, 125, 140), score(2, 1900, 135, 100)]
        precondition(StampVisualMatcher.choose(split, year: 1900, hasFace: true, textNumber: "1")?.automatic == false)
        let paired = [score(1, 1900, 130, 140), score(2, 1920, 200, 190)]
        precondition(StampVisualMatcher.choose(paired, year: 1920, hasFace: true)?.automatic == true)
        precondition(StampVisualMatcher.choose(paired, year: 1920, hasFace: false)?.automatic != true)
        let weak = [score(1, 1900, 130, 140), score(2, 1920, 200, 166)]
        precondition(StampVisualMatcher.choose(weak, year: 1920, hasFace: true)?.automatic != true)

        // A correction needs positive evidence from the inscription, catalog and image.
        // Synthetic numbers keep the checks independent of individual catalog entries.
        func correction(overprint: Bool, original: String = "42", target: String = "43",
                        listed: String? = "7.50l", legend: String = "36 LEI A.B.C.",
                        variety: String? = nil, inkAgrees: Bool = true, gauge: String = "14",
                        color: String = "Blue and yellow-brown", otherYear: Int = 1940,
                        otherGauge: String = "12", hidden: String? = nil, prior: String? = nil) -> Bool {
            let name = overprint ? "Railway bridge, overprinted ABC" : "Railway bridge"
            let stamp = StampIdentification(country: "Example", scottNumber: original, denomination: "36 lei",
                year: "1948", color: color, designSubject: "Railway bridge", format: "Single",
                perforation: gauge, variety: variety ?? (overprint ? "A.B.C. overprint" : ""), textOnStamp: legend)
            let best = ScottMatch.Candidate(number: target, description: name, year: "1948",
                                            denomination: "36l", perforation: "14")
            let other = ScottMatch.Candidate(number: "44", description: "Railway bridge", year: String(otherYear),
                                             denomination: "36l", perforation: otherGauge)
            let first = StampVisualMatcher.Entry(key: 1, candidate: best, year: 1948, color: "blue & fawn")
            let second = StampVisualMatcher.Entry(key: 2, candidate: other, year: otherYear)
            var entries = [first, second]
            if let hidden {
                let third = ScottMatch.Candidate(number: "45", description: name, year: hidden,
                                                 denomination: "36l", perforation: "14")
                entries.append(.init(key: 3, candidate: third, year: Int(hidden.prefix(4))))
            }
            let scores = [StampVisualMatcher.Score(entry: first, vision: 130, lines: 114),
                          StampVisualMatcher.Score(entry: second, vision: overprint ? 170 : 135,
                                                   lines: overprint ? 190 : 115)]
            let text = ScottMatch(originalNumber: original, recommendedNumber: prior, candidates: [best, other])
            return StampVisualMatcher.confirmedCorrection(.init(entry: first, automatic: overprint),
                entries: entries, scores: scores, stamp: stamp, face: "36l", year: 1948,
                text: text, original: original, inkAgrees: inkAgrees, catalogFace: { _ in listed })
        }
        precondition(correction(overprint: true))
        precondition(!correction(overprint: true, legend: "36 LEI"))
        precondition(!correction(overprint: true, legend: "1936 A.B.C."))
        precondition(!correction(overprint: true, legend: "36.50 LEI A.B.C."))
        precondition(!correction(overprint: true, legend: "36 LEI X.A.B.C."))
        precondition(!correction(overprint: true, legend: "36 LEI 1950 A.B.C."))
        precondition(!correction(overprint: true, variety: "Unclear A.B.C. overprint"))
        precondition(!correction(overprint: true, variety: "Inverted A.B.C. overprint"))
        precondition(!correction(overprint: true, inkAgrees: false))
        precondition(!correction(overprint: true, gauge: "11"))
        precondition(correction(overprint: false, legend: "36"))
        precondition(!correction(overprint: false, color: "Violet and green"))
        precondition(!correction(overprint: false, otherYear: 1947))
        precondition(!correction(overprint: false, otherGauge: "14"))
        precondition(!correction(overprint: false, otherGauge: ""))
        for overprint in [true, false] {
            precondition(!correction(overprint: overprint, original: "C42"))
            precondition(!correction(overprint: overprint, target: "43a"))
            precondition(!correction(overprint: overprint, listed: nil))
            precondition(!correction(overprint: overprint, listed: "36l"))
            precondition(!correction(overprint: overprint, listed: "7b"))
            precondition(!correction(overprint: overprint, listed: "2l on 36l"))
            precondition(!correction(overprint: overprint, hidden: "1948"))
            precondition(!correction(overprint: overprint, hidden: "1946-49"))
            precondition(!correction(overprint: overprint, hidden: "1947"))
            precondition(!correction(overprint: overprint, prior: "44"))
        }

        precondition(StampCatalog.edge("Rouletted") == .rouletted)
        precondition(StampCatalog.edge("7½, 8 serp roul type III") == nil)
        precondition(StampCatalog.gauge("11¾ x 12") == (11.75...12.0))
        precondition(StampInk.family("deep ultramarine") == .blue)
        precondition(StampInk.family("blue green") == nil)
        precondition(StampInk.warm.conflicts(with: .blue))
        precondition(!StampInk.blue.conflicts(with: .violet))
        precondition(StampInk.measure(Data()) == nil)

        // Simulated 10 x 12 holes on a dark backing. A missing or light
        // border must leave the result unknown, even on a smooth stamp.
        func swatch(punched: Bool, backing: UInt8 = 0) -> [UInt8] {
            let w = 216, h = 256, m = 8
            var pixels = [UInt8](repeating: backing, count: w * h)
            for y in m..<(h - m) {
                for x in m..<(w - m) {
                    let depthY = min(y - m, h - m - 1 - y)
                    let depthX = min(x - m, w - m - 1 - x)
                    let dx = (x - m) % 20 - 10, dy = (y - m) % 20 - 10
                    if punched && (dx * dx + depthY * depthY < 36 || dy * dy + depthX * depthX < 36) {
                        continue
                    }
                    pixels[y * w + x] = 244
                }
            }
            return pixels.withUnsafeMutableBytes { bytes in
                let ctx = CGContext(data: bytes.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                    bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                    bitmapInfo: CGImageAlphaInfo.none.rawValue)!
                let data = NSMutableData()
                let dest = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil)!
                CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
                precondition(CGImageDestinationFinalize(dest))
                return EdgeCycles.signature(data as Data)
            }
        }
        precondition(EdgeCycles.signature(Data()) == [0, 0])
        precondition(swatch(punched: false) == [1, 1])
        precondition(swatch(punched: false, backing: 244) == [0, 0])
        precondition(swatch(punched: true) == [40, 48])

        print("Stamp catalog regression checks passed")
    }
}
