import Foundation
import ImageIO
import UIKit

@main struct VerifyCatalog {
    static func main() async throws {
        func match(_ stamp: StampIdentification, front: Data? = nil) -> StampIdentification {
            StampCatalog.resolve([stamp], front: front)[0]
        }
        // Optional second pass with the developer's catalog photos and the
        // shipping visual index. No user images are needed in the repository.
        if CommandLine.arguments.count == 3 {
            let root = URL(fileURLWithPath: CommandLine.arguments[2])
            func image(_ file: String) throws -> Data {
                try Data(contentsOf: root.appendingPathComponent(file + ".jpg"))
            }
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
            print("Shared airmail overprint checks passed")
            print("Joined block and sheet checks passed")
            return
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
            precondition(Visual.priceNumerals("2pa on 10pa", in: "١٠ / 10 PARAS / ٢ پاره"))
            precondition(Visual.priceNumerals("80c", in: "OBOCK 1893-94 POSTES 80c", before: 1943))
            precondition(!Visual.priceNumerals("80c", in: "OBOCK 1893-96 POSTES 80c", before: 1943))
            precondition(!Visual.priceNumerals("80c", in: "OBOCK 1893-94 POSTES 80c", before: 1893))
            precondition(!Visual.priceNumerals("30c on 30c", in: "30 centesimi"))
            for bad in ["10 20", "10 + 2", "2.10", "2/10", "٢ ١٠ ٧", "2? 10", "12 10", "1910 2"] {
                precondition(!Visual.priceNumerals("2pa on 10pa", in: bad), bad)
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

        // Test the visual decision independently of Vision and the catalog photographs.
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
