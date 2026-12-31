import Foundation

public struct RuleSection: Identifiable, Sendable, Equatable {
    public let id: String
    public let systemImage: String
    public let title: String
    public let summary: String
    public let bullets: [String]

    public init(id: String, systemImage: String, title: String, summary: String, bullets: [String]) {
        self.id = id
        self.systemImage = systemImage
        self.title = title
        self.summary = summary
        self.bullets = bullets
    }
}

public enum RulesCatalog {
    public static func sections(for settings: GameSettings) -> [RuleSection] {
        let totalTime = GeoMath.formatDuration(TimeInterval(settings.gameDurationSeconds))
        let headStart = GeoMath.formatDuration(TimeInterval(settings.headStartSeconds))
        let pingInterval = GeoMath.formatDuration(TimeInterval(settings.pingIntervalSeconds))
        let hunterVisibility = settings.showHuntersToFugitive
            ? "In dit spel ziet de vluchteling wél de live posities van de jagers."
            : "Klassieke StukTV-regel: de vluchteling ziet de jagers NIET op de kaart."

        var list = [
            RuleSection(
                id: "doel",
                systemImage: "target",
                title: "1. Doel van het spel",
                summary: "Eén of meerdere vluchtelingen/teams proberen uit handen te blijven van de jagers gedurende \(totalTime).",
                bullets: [
                    "De vluchtelingen winnen als de klok afloopt terwijl minstens één speler/team nog vrij is.",
                    settings.isTagOnlyCatch
                        ? "De jagers winnen zodra alle vluchtelingen fysiek zijn aangetikt en bevestigd."
                        : "De jagers winnen zodra alle vluchtelingen binnen de vangststraal zijn getikt en bevestigd.",
                    "Elke vluchteling/team krijgt een eigen gekleurde GPS-ping met naam op de kaart."
                ]
            ),
            RuleSection(
                id: "voorsprong",
                systemImage: "figure.run",
                title: "2. Voorsprong",
                summary: "Na het startsignaal krijgt de vluchteling \(headStart) voorsprong.",
                bullets: [
                    "Tijdens de voorsprong worden er nog geen GPS-pings verzonden.",
                    "Jagers moeten wachten op het startpunt tot de voorsprong voorbij is.",
                    "Zodra de voorsprong afloopt, verschijnt direct GPS-ping #1."
                ]
            ),
            RuleSection(
                id: "pings",
                systemImage: "dot.radiowaves.left.and.right",
                title: "3. GPS-locatiepings",
                summary: "Tijdens de jacht ontvangen jagers elke \(pingInterval) een GPS-ping van de vluchteling.",
                bullets: [
                    "Live locatie van de vluchteling blijft altijd verborgen voor jagers.",
                    "De oranje cirkel rond de laatste ping groeit mee met de verstreken tijd.",
                    hunterVisibility
                ]
            ),
            RuleSection(
                id: "vervoer",
                systemImage: "car.fill",
                title: "4. Vervoermiddelen",
                summary: "De vluchteling mag maximaal \(settings.maxVehicleMinutes) minuten achter elkaar hetzelfde voertuig gebruiken.",
                bullets: [
                    "Geen vooraf klaargezette eigen auto's of handlangers.",
                    "Liften, fietsen en openbaar vervoer zijn toegestaan (binnen de tijdslimiet).",
                    "De vluchteling mag hetzelfde voertuigtype niet onmiddellijk achter elkaar blijven gebruiken."
                ]
            ),
            RuleSection(
                id: "vangst",
                systemImage: "hand.raised.fill",
                title: "5. Vangst & Verificatie",
                summary: settings.isTagOnlyCatch
                    ? "Een vangst telt alleen wanneer een jager de vluchteling fysiek aantikt."
                    : "Een vangst telt wanneer een jager de vluchteling aantikt of binnen \(settings.catchRadiusMeters) m staat.",
                bullets: [
                    "De jager tikt op 'Vangst melden' in de app.",
                    "De vluchteling krijgt direct een melding om de vangst te bevestigen of af te wijzen.",
                    "Bij geen reactie kan de spelleider een vangst geforceerd bevestigen."
                ]
            ),
            RuleSection(
                id: "veiligheid",
                systemImage: "shield.checkered",
                title: "6. Veiligheid & Fair Play",
                summary: "Jachtseizoen speel je met gezond verstand en respect voor anderen.",
                bullets: [
                    "Houd je altijd aan de verkeersregels — niet appen tijdens het rijden.",
                    "Betreed geen verboden of privéterreinen en breek niets open.",
                    "Zorg dat alle spelers starten met een volle batterij of powerbank."
                ]
            )
        ]

        if settings.randomChallengesEnabled {
            list.append(
                RuleSection(
                    id: "evas-opdrachten",
                    systemImage: "theatermasks.fill",
                    title: "7. Eva's random opdrachten",
                    summary: "Bij elke GPS-ping krijgen jullie een keiharde random dierenopdracht!",
                    bullets: [
                        "Bijvoorbeeld: doe een haan, duif, hond of kat na — allemaal HEEL HARD!",
                        "Tik op 'Uitgevoerd' zodra je hem hebt gedaan, of op 'Nieuwe' voor een andere opdracht.",
                        "Hoe harder je hem doet, hoe groter de kans dat de anderen je horen!"
                    ]
                )
            )
        }

        return list
    }
}
