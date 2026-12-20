import Foundation
import ImageIO
import UIKit

@main struct VerifyCatalog {
    static func main() async throws {
        func match(_ stamp: StampIdentification, front: Data? = nil) -> StampIdentification {
            StampCatalog.resolve([stamp], front: front)[0]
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
