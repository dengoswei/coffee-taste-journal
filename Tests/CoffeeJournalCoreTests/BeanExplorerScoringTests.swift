import Foundation
import XCTest
@testable import CoffeeJournalCore

final class BeanExplorerScoringTests: XCTestCase {
    func testScreenshotMissingOriginCandidatesMatchPortableScoresExactly() throws {
        struct Document: Decodable {
            let candidates: [FixtureCandidate]
            struct Expected: Decodable {
                let ranking: [String]
                let scores: [String: [String: Double]]
            }
            let expected: Expected
        }
        let url = repositoryURL.appendingPathComponent("eval/coffee_taste/discover-missing-origin-2026-10-18.json")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let document = try decoder.decode(Document.self, from: Data(contentsOf: url))
        let scorer = try BeanExplorerScorer(profile: loadProfile())
        let result = try scorer.compare(document.candidates.map(makeCandidate))
        XCTAssertEqual(result.ranking.map(\.candidateID), document.expected.ranking)
        XCTAssertTrue(result.excluded.isEmpty)
        for score in result.ranking {
            XCTAssertEqual(score.fit, document.expected.scores[score.id]?["fit"])
            XCTAssertEqual(score.novelty, document.expected.scores[score.id]?["novelty"])
            XCTAssertEqual(score.missingInputs, ["origin"])
        }
    }

    func testMissingOriginHasZeroFitAndNoveltyContributionWithoutRescaling() throws {
        let url = repositoryURL.appendingPathComponent("Sources/CoffeeJournalApp/Resources/TasteProfile/profile-prior.json")
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var statistics = try XCTUnwrap(object["statistics"] as? [String: Any])
        statistics["global_prior_rating"] = 1.5
        statistics["category_stats"] = [["feature": "fruit.citrus", "n": 6, "weighted_rating": 3]]
        statistics["origin_stats"] = [["feature": "Ethiopia", "n": 6, "weighted_rating": 3]]
        statistics["process_stats"] = [["feature": "Washed", "n": 6, "weighted_rating": 3]]
        statistics["variety_stats"] = [] as [[String: Any]]
        statistics["roast_style_stats"] = [] as [[String: Any]]
        statistics["top_tier_families"] = [] as [String]
        object["statistics"] = statistics
        let profile = try BeanExplorerProfile.decode(JSONSerialization.data(withJSONObject: object))
        let scorer = try BeanExplorerScorer(profile: profile)
        for origin in ["", "  \n"] {
            let missing = BeanExplorerScoreCandidate(
                id: "missing", roaster: "", name: "Gesha", origin: origin,
                process: "Washed", descriptors: ["orange"], isConfirmed: false, isProvisional: true,
                confirmedFields: ["process", "flavor_notes"],
                fieldProvenance: ["process": .extracted, "flavor_notes": .extracted],
                unresolvedFields: ["origin"]
            )
            XCTAssertNil(scorer.exclusionReason(missing))
            let score = try XCTUnwrap(scorer.compare([missing]).ranking.first)
            // Empirical Bayes (n=6, wr=3, m=5, mu0=1.5) -> smoothed 77.2727.
            // Fit = 77.2727*0.75 + 0*0.15 + 77.2727*0.10 = 65.7; Novelty = (1 - 6/8)*20 = 5.0.
            XCTAssertEqual(score.fit, 65.7)
            XCTAssertEqual(score.novelty, 5.0)
            XCTAssertEqual(score.missingInputs, ["origin"])
            XCTAssertEqual(score.estateSignatureBonus, 0)
            XCTAssertFalse(score.noveltyDimensions.contains("an origin absent from this profile snapshot"))
            XCTAssertTrue(score.recommendationReason(frontier: false).contains("Origin is missing"))
        }
        let known = try scorer.compare([candidate(id: "known", origin: "Ethiopia", process: "Washed", descriptors: ["orange"])])
        XCTAssertEqual(known.bestSupportedMatch.fit, 77.3)
        XCTAssertEqual(known.bestSupportedMatch.novelty, 10.0)
        let unfamiliar = try scorer.compare([candidate(id: "unfamiliar", origin: "Ecuador", process: "Washed", descriptors: ["orange"])])
        XCTAssertEqual(unfamiliar.bestSupportedMatch.fit, 73.2)
        XCTAssertEqual(unfamiliar.bestSupportedMatch.novelty, 25.0)
    }

    func testBothImplementationsConsumeTheCommittedContractFixtures() throws {
        let document = try loadFixtures()
        let scorer = try BeanExplorerScorer(profile: loadProfile())

        let scoreCandidates = document.scoreCases.map { makeCandidate($0.candidate) }
        let scored = try scorer.compare(scoreCandidates)
        let scoredByID = Dictionary(uniqueKeysWithValues: scored.ranking.map { ($0.candidateID, $0) })
        for fixture in document.scoreCases {
            XCTAssertEqual(scoredByID[fixture.candidate.id]?.fit, fixture.expected.fitScore)
            XCTAssertEqual(scoredByID[fixture.candidate.id]?.novelty, fixture.expected.noveltyScore)
            XCTAssertEqual(scoredByID[fixture.candidate.id]?.matchedFamilies, fixture.expected.familyLabels)
            XCTAssertEqual(scoredByID[fixture.candidate.id]?.noveltyDimensions, fixture.expected.noveltyDimensions)
            XCTAssertEqual(scoredByID[fixture.candidate.id]?.roastStyle, fixture.expected.roastStyle)
            XCTAssertEqual(scoredByID[fixture.candidate.id]?.rarityHighlights, fixture.expected.rarityHighlights ?? [])
            XCTAssertEqual(
                scoredByID[fixture.candidate.id]?.recommendationReason(frontier: false),
                fixture.expected.recommendationReason
            )
        }

        for fixture in document.comparisonCases {
            let comparison = try scorer.compare(fixture.candidates.map(makeCandidate))
            XCTAssertEqual(comparison.ranking.map(\.candidateID), fixture.expectedRanking)
            XCTAssertEqual(comparison.bestSupportedMatch.candidateID, fixture.expectedBest)
            XCTAssertEqual(comparison.frontierPick?.candidateID, fixture.expectedFrontier)
            XCTAssertEqual(comparison.fitBands.map { $0.scores.map(\.candidateID) }, fixture.expectedBands)
            for score in comparison.ranking {
                let actual = score.familiarBridges.map {
                    ExpectedBridge(category: $0.familyID, topTierCount: $0.lovedCount, observations: $0.observations)
                }
                XCTAssertEqual(actual, fixture.expectedBridges[score.candidateID])
            }
        }

        for fixture in document.eligibilityCases {
            XCTAssertEqual(
                scorer.exclusionReason(makeCandidate(fixture.candidate)),
                fixture.expectedReason
            )
        }

        for fixture in document.normalizationCases {
            XCTAssertEqual(BeanExplorerScorer.contractNormalize(fixture.input), fixture.expected)
        }
        for fixture in document.flavorCases {
            let input = candidate(id: "coverage", descriptors: [fixture.descriptor])
            XCTAssertEqual(
                try XCTUnwrap(scorer.normalizedCandidate(input).preMatchedFamilies).sorted(),
                fixture.expectedFamilies.sorted(), fixture.descriptor
            )
            XCTAssertEqual(
                scorer.unmatchedDescriptors([fixture.descriptor]),
                fixture.expectedFamilies.isEmpty ? [fixture.descriptor] : [],
                fixture.descriptor
            )
        }
        for fixture in document.sellerIntensityCases {
            XCTAssertEqual(scorer.unmatchedDescriptors([fixture.descriptor]), [], fixture.descriptor)
            let input = candidate(id: "intensity", descriptors: [fixture.descriptor])
            XCTAssertEqual(try XCTUnwrap(scorer.normalizedCandidate(input).preMatchedFamilies), [], fixture.descriptor)
        }
        for group in document.roasterAliasGroups {
            XCTAssertEqual(Set(group.map { RoasterIdentity.canonicalKey($0) }).count, 1)
            XCTAssertNotNil(RoasterIdentity.canonicalKey(group[0]))
            XCTAssertTrue(group.allSatisfy { RoasterIdentity.displayName($0.uppercased()) == group[0] })
        }
        for group in document.originAliasGroups {
            XCTAssertTrue(group.allSatisfy { BeanExplorerScorer.canonicalOrigin($0.uppercased()) == group[0] })
        }
        XCTAssertEqual(BeanExplorerScorer.canonicalOrigin("布隆迪/坦尚尼亞"), "Burundi / Tanzania")
        XCTAssertEqual(RoasterIdentity.displayName("只写中文的烘焙商"), "只写中文的烘焙商")
        for fixture in document.roundingCases {
            XCTAssertEqual(BeanExplorerScorer.contractRoundTenth(fixture.input), fixture.expected)
        }
        for fixture in document.bandCases {
            let scores = fixture.fits.enumerated().map { index, fit in
                BeanExplorerScore(
                    candidateID: "band-\(index)",
                    roaster: "",
                    name: "",
                    fit: fit,
                    novelty: 0,
                    matchedFamilies: [],
                    familiarBridges: [],
                    noveltyDimensions: []
                )
            }
            XCTAssertEqual(
                BeanExplorerScorer.makeFitBands(scores, threshold: 1.5).map { $0.scores.map(\.candidateID) },
                fixture.expected
            )
        }
        for fixture in document.bridgeBoundaryCases {
            XCTAssertEqual(
                BeanExplorerScorer.bridgeQualifies(
                    topTierCount: fixture.topTierCount,
                    observations: fixture.observations,
                    profile: scorer.profile
                ),
                fixture.expected
            )
        }
        for fixture in document.roleCases {
            let rows = fixture.rows.map { row in
                BeanExplorerScore(
                    candidateID: row.candidateId,
                    roaster: "",
                    name: "",
                    fit: row.profileFitScore,
                    novelty: row.profileNoveltyScore,
                    matchedFamilies: [],
                    familiarBridges: row.familiarBridges.isEmpty ? [] : [
                        .init(familyID: "fixture", familyName: "Fixture", lovedCount: 3, observations: 6)
                    ],
                    noveltyDimensions: []
                )
            }
            let resolved = BeanExplorerScorer.resolveScoredRows(rows, profile: scorer.profile)
            XCTAssertEqual(resolved.ranking.map(\.candidateID), fixture.expectedRanking)
            XCTAssertEqual(resolved.bestSupportedMatch.candidateID, fixture.expectedBest)
            XCTAssertEqual(resolved.frontierPick?.candidateID, fixture.expectedFrontier)
            XCTAssertEqual(resolved.fitBands.map { $0.scores.map(\.candidateID) }, fixture.expectedBands)
        }
    }

    func testSwiftScoresMatchGeneratedPythonParityFixtures() throws {
        let scorer = try BeanExplorerScorer(profile: loadProfile())
        let result = try scorer.compare([
            candidate(
                id: "fixture-colombia-washed",
                roaster: "Fixture Roaster A",
                name: "Citrus Lot",
                origin: "Colombia",
                process: "Washed",
                descriptors: ["orange", "nectarine", "clean"]
            ),
            candidate(
                id: "fixture-ethiopia-natural",
                roaster: "Fixture Roaster B",
                name: "Berry Lot",
                origin: "Ethiopia",
                process: "Natural",
                descriptors: ["blueberry", "jasmine"]
            ),
            candidate(
                id: "fixture-unknown-experimental",
                roaster: "Fixture Roaster C",
                name: "Tropical Lot",
                origin: "Ecuador",
                process: "Experimental",
                descriptors: ["mango", "cardamom"]
            ),
        ])

        let byID = Dictionary(uniqueKeysWithValues: result.ranking.map { ($0.candidateID, $0) })
        XCTAssertEqual(byID["fixture-colombia-washed"]?.fit, 68.7)
        XCTAssertEqual(byID["fixture-colombia-washed"]?.novelty, 0.0)
        XCTAssertEqual(byID["fixture-ethiopia-natural"]?.fit, 65.8)
        XCTAssertEqual(byID["fixture-ethiopia-natural"]?.novelty, 0.0)
        XCTAssertEqual(byID["fixture-unknown-experimental"]?.fit, 68.3)
        XCTAssertEqual(byID["fixture-unknown-experimental"]?.novelty, 37.5)
        XCTAssertEqual(result.bestSupportedMatch.candidateID, "fixture-colombia-washed")
        XCTAssertEqual(result.frontierPick?.candidateID, "fixture-unknown-experimental")
    }

    func testDiscoverSixteenCandidateAppAndPortableContractAlignExactly() throws {
        let scorer = try BeanExplorerScorer(profile: loadProfile())
        let url = repositoryURL
            .appendingPathComponent("eval/coffee_taste/discover-portable-alignment-2026-09-05.json")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let fixture = try decoder.decode(DiscoverAlignmentDocument.self, from: Data(contentsOf: url))
        let normalized = fixture.candidates.map(makeCandidate).map(scorer.normalizedCandidate)
        let result = try scorer.compare(normalized)

        XCTAssertEqual(result.profileID, fixture.profileId)
        XCTAssertEqual(result.scorerVersion, fixture.scorerVersion)
        XCTAssertEqual(result.ranking.map(\.candidateID), fixture.expected.ranking)
        XCTAssertEqual(result.bestSupportedMatch.candidateID, fixture.expected.best)
        XCTAssertEqual(
            result.ranking.filter {
                $0.fit == result.bestSupportedMatch.fit && $0.novelty == result.bestSupportedMatch.novelty
            }.map(\.candidateID),
            fixture.expected.topFitCandidates
        )
        XCTAssertEqual(result.frontierPick?.candidateID, fixture.expected.frontier)
        XCTAssertEqual(
            result.excluded,
            fixture.expected.excluded.map { .init(candidateID: $0.candidateId, reason: $0.reason) }
        )

        let byID = Dictionary(uniqueKeysWithValues: result.ranking.map { ($0.candidateID, $0) })
        let normalizedByID = Dictionary(uniqueKeysWithValues: normalized.map { ($0.id, $0) })
        for (candidateID, expected) in fixture.expected.scores {
            XCTAssertEqual(byID[candidateID]?.fit, expected.fit)
            XCTAssertEqual(byID[candidateID]?.novelty, expected.novelty)
            XCTAssertEqual(normalizedByID[candidateID]?.preMatchedFamilies, expected.families)
            XCTAssertEqual(byID[candidateID]?.noveltyDimensions, expected.noveltyDimensions)
            XCTAssertEqual(
                byID[candidateID]?.recommendationReason(frontier: false),
                fixture.expected.allCandidateReasons[candidateID]
            )
        }
        XCTAssertEqual(
            result.bestSupportedMatch.recommendationReason(frontier: false),
            fixture.expected.recommendationReasons.bestSupportedMatch
        )
        XCTAssertEqual(
            result.frontierPick?.recommendationReason(frontier: true),
            fixture.expected.recommendationReasons.frontierPick
        )
        XCTAssertTrue(result.bestSupportedMatch.recommendationReason(frontier: false).contains("Seller notes are claims"))
    }

    func testDiscoverChineseEnglishAndBilingualInputsAreExactlyEquivalent() throws {
        let scorer = try BeanExplorerScorer(profile: loadProfile())
        let url = repositoryURL
            .appendingPathComponent("eval/coffee_taste/discover-portable-alignment-2026-09-05.json")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let fixture = try decoder.decode(DiscoverAlignmentDocument.self, from: Data(contentsOf: url))
        let variants = [
            fixture.candidates.map { makeCandidate($0, descriptors: $0.descriptorsZh) },
            fixture.candidates.map { makeCandidate($0, descriptors: $0.descriptorsEn) },
            fixture.candidates.map(makeCandidate),
        ]
        let results = try variants.map { try scorer.compare($0.map(scorer.normalizedCandidate)) }
        let reference = results[0]
        for result in results.dropFirst() {
            XCTAssertEqual(result.ranking.map(\.candidateID), reference.ranking.map(\.candidateID))
            XCTAssertEqual(result.excluded, reference.excluded)
            let rows = Dictionary(uniqueKeysWithValues: result.ranking.map { ($0.candidateID, $0) })
            for expected in reference.ranking {
                XCTAssertEqual(rows[expected.candidateID]?.matchedFamilies, expected.matchedFamilies)
                XCTAssertEqual(rows[expected.candidateID]?.fit, expected.fit)
                XCTAssertEqual(rows[expected.candidateID]?.novelty, expected.novelty)
            }
        }
    }

    func testEstateSignatureBonusRequiresOriginEstateAndVariety() throws {
        let scorer = try BeanExplorerScorer(profile: loadProfile())
        let base = BeanExplorerScoreCandidate(
            id: "deborah",
            roaster: "Savage Coffees",
            name: "Afterglow",
            farm: "Finca Deborah",
            variety: "Gesha",
            origin: "Panama",
            process: "Natural",
            descriptors: ["strawberry"],
            isConfirmed: true,
            confirmedFields: ["roaster", "name", "origin", "process", "flavor_notes"],
            fieldProvenance: [
                "roaster": .userEntered,
                "name": .userEntered,
                "origin": .userEntered,
                "process": .userEntered,
                "flavor_notes": .userEntered,
            ]
        )
        let matched = try scorer.compare([base]).ranking[0]
        XCTAssertEqual(matched.estateSignatureLabel, "Finca Deborah × Panama Gesha")
        XCTAssertEqual(matched.estateSignatureBonus, 3.0)
        XCTAssertTrue(matched.recommendationReason(frontier: false).contains("+3.0 Fit"))

        let mismatches = [
            BeanExplorerScoreCandidate(
                id: "wrong-origin", roaster: base.roaster, name: base.name,
                farm: base.farm, variety: base.variety, origin: "Colombia",
                process: base.process, descriptors: base.descriptors, isConfirmed: true,
                confirmedFields: base.confirmedFields, fieldProvenance: base.fieldProvenance
            ),
            BeanExplorerScoreCandidate(
                id: "wrong-estate", roaster: base.roaster, name: base.name,
                farm: "Don Eduardo Estate", variety: base.variety, origin: base.origin,
                process: base.process, descriptors: base.descriptors, isConfirmed: true,
                confirmedFields: base.confirmedFields, fieldProvenance: base.fieldProvenance
            ),
            BeanExplorerScoreCandidate(
                id: "wrong-variety", roaster: base.roaster,
                name: "巴拿马 黛博拉 Afterglow Catuai",
                farm: base.farm, variety: "Catuai", origin: base.origin,
                process: base.process, descriptors: base.descriptors, isConfirmed: true,
                confirmedFields: base.confirmedFields, fieldProvenance: base.fieldProvenance
            ),
        ]
        for score in try scorer.compare(mismatches).ranking {
            XCTAssertNil(score.estateSignatureLabel)
            XCTAssertEqual(score.estateSignatureBonus, 0.0)
        }
    }

    func testBareChineseDeborahNameMatchesOnlyWithPanamaGesha() throws {
        let scorer = try BeanExplorerScorer(profile: loadProfile())
        let base = BeanExplorerScoreCandidate(
            id: "deborah-chinese-cached-extract",
            roaster: "Savage Coffees",
            name: "巴拿马 黛博拉 Afterglow 瑰夏",
            farm: "",
            variety: "瑰夏",
            origin: "巴拿马",
            process: "传统日晒",
            descriptors: ["香槟", "草莓", "奶油"],
            isConfirmed: true,
            confirmedFields: ["roaster", "name", "origin", "process", "flavor_notes"],
            fieldProvenance: [
                "roaster": .userEntered,
                "name": .userEntered,
                "origin": .userEntered,
                "process": .userEntered,
                "flavor_notes": .userEntered,
            ]
        )

        let matched = try scorer.compare([base]).ranking[0]
        XCTAssertEqual(matched.estateSignatureLabel, "Finca Deborah × Panama Gesha")
        XCTAssertEqual(matched.estateSignatureBonus, 3.0)

        let mismatches = [
            BeanExplorerScoreCandidate(
                id: "wrong-origin", roaster: base.roaster, name: base.name,
                farm: base.farm, variety: base.variety, origin: "Colombia",
                process: base.process, descriptors: base.descriptors, isConfirmed: true,
                confirmedFields: base.confirmedFields, fieldProvenance: base.fieldProvenance
            ),
            BeanExplorerScoreCandidate(
                id: "wrong-variety", roaster: base.roaster,
                name: "巴拿马 黛博拉 Afterglow Catuai",
                farm: base.farm, variety: "Catuai", origin: base.origin,
                process: base.process, descriptors: base.descriptors, isConfirmed: true,
                confirmedFields: base.confirmedFields, fieldProvenance: base.fieldProvenance
            ),
        ]
        for score in try scorer.compare(mismatches).ranking {
            XCTAssertNil(score.estateSignatureLabel)
            XCTAssertEqual(score.estateSignatureBonus, 0.0)
        }
    }

    func testScoringExcludesUnconfirmedAndMissingEvidenceInsteadOfUsingNeutralDefaults() throws {
        let scorer = try BeanExplorerScorer(profile: loadProfile())

        XCTAssertEqual(
            scorer.exclusionReason(candidate(id: "unconfirmed", isConfirmed: false)),
            "Confirm this candidate after reviewing the extracted fields."
        )
        XCTAssertNil(scorer.exclusionReason(candidate(id: "missing-origin", origin: "")))
        XCTAssertEqual(
            scorer.exclusionReason(candidate(id: "unknown-note", descriptors: ["silky"])),
            "Add at least one seller flavor note recognized by the profile."
        )
        XCTAssertNil(scorer.exclusionReason(candidate(id: "missing-name", name: "")))
        XCTAssertNil(scorer.exclusionReason(candidate(id: "missing-roaster", roaster: "")))
        XCTAssertNil(
            scorer.exclusionReason(
                candidate(id: "non-scoring-uncertainty", unresolvedFields: ["farm", "variety"])
            )
        )
        XCTAssertEqual(
            scorer.exclusionReason(
                candidate(id: "scoring-uncertainty", unresolvedFields: ["farm", "origin"])
            ),
            "Resolve uncertain score inputs before comparison."
        )
    }

    func testExplicitMultiOriginBlendCanScoreWithoutInventingAnOrigin() throws {
        let scorer = try BeanExplorerScorer(profile: loadProfile())
        XCTAssertTrue(BeanExplorerScorer.explicitlyLabelsMultiOriginBlend("Boulder Blend"))
        XCTAssertTrue(BeanExplorerScorer.explicitlyLabelsMultiOriginBlend("Boulder 招牌拼配"))
        XCTAssertFalse(BeanExplorerScorer.explicitlyLabelsMultiOriginBlend("Boulder"))
        let blend = BeanExplorerScoreCandidate(
            id: "boulder-blend",
            roaster: "Prodigal Coffee",
            name: "Boulder Blend",
            origin: "",
            process: "Washed, Natural, Honey",
            descriptors: ["berries", "bright acidity", "juicy"],
            isConfirmed: false,
            isProvisional: true,
            isMultiOriginBlend: true,
            confirmedFields: ["roaster", "name", "process", "flavor_notes"],
            fieldProvenance: [
                "roaster": .extracted,
                "name": .extracted,
                "process": .extracted,
                "flavor_notes": .extracted,
            ],
            preMatchedFamilies: ["fruit.berry"]
        )

        XCTAssertNil(scorer.exclusionReason(blend))
        let knownOrigin = BeanExplorerScoreCandidate(
            id: "known-origin",
            roaster: blend.roaster,
            name: "Known Origin Coffee",
            origin: "Peru",
            process: blend.process,
            descriptors: blend.descriptors,
            isConfirmed: false,
            isProvisional: true,
            confirmedFields: ["roaster", "name", "origin", "process", "flavor_notes"],
            fieldProvenance: [
                "roaster": .extracted,
                "name": .extracted,
                "origin": .extracted,
                "process": .extracted,
                "flavor_notes": .extracted,
            ],
            preMatchedFamilies: ["fruit.berry"]
        )
        let saturatedOrigin = BeanExplorerScoreCandidate(
            id: "saturated-origin",
            roaster: blend.roaster,
            name: "Colombia Coffee",
            origin: "Colombia",
            process: blend.process,
            descriptors: blend.descriptors,
            isConfirmed: false,
            isProvisional: true,
            confirmedFields: ["roaster", "name", "origin", "process", "flavor_notes"],
            fieldProvenance: [
                "roaster": .extracted,
                "name": .extracted,
                "origin": .extracted,
                "process": .extracted,
                "flavor_notes": .extracted,
            ],
            preMatchedFamilies: ["fruit.berry"]
        )
        let scores = try scorer.compare([blend, knownOrigin, saturatedOrigin]).ranking
        let scoresByID = Dictionary(uniqueKeysWithValues: scores.map { ($0.id, $0) })
        // Peru (n=6 vs full 8) adds (1 - 6/8)*20 = 5.0 origin novelty; Colombia (n>=8) adds 0.0; blend adds 0.0.
        XCTAssertEqual(
            try XCTUnwrap(scoresByID[blend.id]).novelty,
            try XCTUnwrap(scoresByID[knownOrigin.id]).novelty - 5.0
        )
        XCTAssertEqual(
            try XCTUnwrap(scoresByID[blend.id]).novelty,
            try XCTUnwrap(scoresByID[saturatedOrigin.id]).novelty
        )

        let unlabeledMissingOrigin = BeanExplorerScoreCandidate(
            id: "missing-origin",
            roaster: blend.roaster,
            name: "Boulder",
            origin: "",
            process: blend.process,
            descriptors: blend.descriptors,
            isConfirmed: false,
            isProvisional: true,
            confirmedFields: blend.confirmedFields,
            fieldProvenance: blend.fieldProvenance
        )
        XCTAssertNil(scorer.exclusionReason(unlabeledMissingOrigin))
    }

    func testProvisionalCandidateCanScoreWithoutMarkingItConfirmed() throws {
        let scorer = try BeanExplorerScorer(profile: loadProfile())
        let provisional = BeanExplorerScoreCandidate(
            id: "provisional",
            roaster: "SEY",
            name: "Keramo",
            origin: "Ethiopia",
            process: "Honey",
            descriptors: ["berries"],
            isConfirmed: false,
            isProvisional: true,
            confirmedFields: ["roaster", "name", "origin", "process", "flavor_notes"],
            fieldProvenance: [
                "roaster": .extracted,
                "name": .extracted,
                "origin": .extracted,
                "process": .extracted,
                "flavor_notes": .extracted,
            ],
            unresolvedFields: [],
            preMatchedFamilies: ["fruit.berry"]
        )

        XCTAssertNil(scorer.exclusionReason(provisional))
        XCTAssertNoThrow(try scorer.compare([provisional]))
    }

    func testFrontierIsNullWhenNoDistinctCandidateHasFamiliarBridge() throws {
        let scorer = try BeanExplorerScorer(profile: loadProfile())
        let result = try scorer.compare([
            candidate(id: "one", name: "Tea One", descriptors: ["black tea"]),
            candidate(id: "two", name: "Tea Two", origin: "Ecuador", process: "Experimental", descriptors: ["oolong"]),
        ])

        XCTAssertNil(result.frontierPick)
    }

    func testConfirmRejectsUncertaintyAndFieldEditResolvesOnlyChangedField() throws {
        var session = BeanExplorerSession()
        let candidate = try session.addManualCandidate(
            .init(
                roaster: "April",
                name: "Volcan Azul",
                origin: "Costa Rica",
                process: "Washed",
                flavorNotes: ["Nectarine"],
                uncertainFields: ["origin"]
            )
        )

        XCTAssertThrowsError(try session.confirmCandidate(id: candidate.id)) { error in
            XCTAssertEqual(
                error as? BeanExplorerSessionError,
                .unresolvedCandidateFields(["origin"])
            )
        }
        XCTAssertFalse(session.activeCandidates[0].isConfirmed)
        XCTAssertEqual(session.activeCandidates[0].draft.uncertainFields, ["origin"])

        var edited = session.activeCandidates[0].draft
        edited.origin = "Colombia"
        try session.updateCandidate(id: candidate.id, draft: edited)
        try session.confirmCandidate(id: candidate.id)
        XCTAssertTrue(session.activeCandidates[0].isConfirmed)
        XCTAssertTrue(session.activeCandidates[0].draft.uncertainFields.isEmpty)
        XCTAssertEqual(session.activeCandidates[0].fieldProvenance["origin"], .userEntered)
        XCTAssertTrue(session.activeCandidates[0].confirmedFields.contains("origin"))

        try session.updateCandidate(id: candidate.id, draft: session.activeCandidates[0].draft)
        XCTAssertFalse(session.activeCandidates[0].isConfirmed)
    }
    
    // MARK: - Normalize Contract Tests
    
    func testScorerIgnoresPreMatchedFamiliesWhenLocalLexiconCannotMatch() throws {
        let scorer = try BeanExplorerScorer(profile: loadProfile())
        
        // Without pre-matched families: uses lexicon matching
        let withoutPrematched = try scorer.compare([
            candidate(
                id: "test-lexicon",
                descriptors: ["orange", "nectarine"]
            )
        ])
        XCTAssertTrue(withoutPrematched.ranking[0].matchedFamilies.contains("Citrus"))
        XCTAssertTrue(withoutPrematched.ranking[0].matchedFamilies.contains("Stone fruit"))
        
        // Caller-supplied families cannot bypass the local lexicon.
        let candidateWithPrematched = BeanExplorerScoreCandidate(
            id: "test-prematched",
            roaster: "Test Roaster",
            name: "Test Coffee",
            origin: "Colombia",
            process: "Washed",
            descriptors: ["未知香气甲", "未知香气乙"],
            isConfirmed: true,
            confirmedFields: ["roaster", "name", "origin", "process", "flavor_notes"],
            fieldProvenance: [
                "roaster": .userEntered,
                "name": .userEntered,
                "origin": .userEntered,
                "process": .userEntered,
                "flavor_notes": .userEntered,
            ],
            unresolvedFields: [],
            preMatchedFamilies: ["fruit.berry", "fruit.tropical"]
        )
        
        XCTAssertThrowsError(try scorer.compare([candidateWithPrematched]))
        XCTAssertEqual(scorer.normalizedCandidate(candidateWithPrematched).preMatchedFamilies, [])
    }
    
    func testExclusionIgnoresCallerSuppliedFamiliesAndRequiresLexiconMatch() throws {
        let scorer = try BeanExplorerScorer(profile: loadProfile())
        
        // Without pre-matched: fails on unknown descriptor
        let unknown = candidate(id: "unknown", descriptors: ["unknown-flavor"])
        XCTAssertEqual(
            scorer.exclusionReason(unknown),
            "Add at least one seller flavor note recognized by the profile."
        )
        
        // A caller-supplied family cannot make an unknown descriptor scorable.
        let candidateWithPrematched = BeanExplorerScoreCandidate(
            id: "prematched-unknown-descriptor",
            roaster: "Test",
            name: "Test",
            origin: "Colombia",
            process: "Washed",
            descriptors: ["未知风味"],  // Unknown Chinese term
            isConfirmed: true,
            confirmedFields: ["roaster", "name", "origin", "process", "flavor_notes"],
            fieldProvenance: [
                "roaster": .userEntered,
                "name": .userEntered,
                "origin": .userEntered,
                "process": .userEntered,
                "flavor_notes": .userEntered,
            ],
            unresolvedFields: [],
            preMatchedFamilies: ["fruit.citrus"]
        )
        
        XCTAssertEqual(
            scorer.exclusionReason(candidateWithPrematched),
            "Add at least one seller flavor note recognized by the profile."
        )
        
        // With empty pre-matched families: fails
        let emptyPrematched = BeanExplorerScoreCandidate(
            id: "empty-prematched",
            roaster: "Test",
            name: "Test",
            origin: "Colombia",
            process: "Washed",
            descriptors: ["unknown"],
            isConfirmed: true,
            confirmedFields: ["roaster", "name", "origin", "process", "flavor_notes"],
            fieldProvenance: [
                "roaster": .userEntered,
                "name": .userEntered,
                "origin": .userEntered,
                "process": .userEntered,
                "flavor_notes": .userEntered,
            ],
            unresolvedFields: [],
            preMatchedFamilies: []
        )
        
        XCTAssertEqual(
            scorer.exclusionReason(emptyPrematched),
            "Add at least one seller flavor note recognized by the profile."
        )
    }

    func testDeterministicNormalizationPrefersLongestPhrasesAndAliases() throws {
        let scorer = try BeanExplorerScorer(profile: loadProfile())
        let raw = candidate(
            id: "compound-terms",
            origin: "巴拿马",
            process: "二氧化碳浸渍水洗",
            descriptors: ["苹果花", "apple blossom", "杏仁", "almond"]
        )

        let normalized = scorer.normalizedCandidate(raw)

        XCTAssertEqual(normalized.origin, "Panama")
        XCTAssertEqual(normalized.process, "Carbonic Maceration")
        XCTAssertEqual(normalized.preMatchedFamilies, ["cocoa_nut", "floral"])
        XCTAssertEqual(
            scorer.normalizedCandidate(candidate(
                id: "echo-process",
                process: "CM果皮茶共发酵混合水洗",
                descriptors: ["玫瑰茶"]
            )).process,
            "Carbonic Maceration"
        )
        XCTAssertEqual(
            scorer.normalizedCandidate(candidate(id: "rose-tea", descriptors: ["玫瑰茶"]))
                .preMatchedFamilies,
            ["floral", "tea"]
        )
        XCTAssertEqual(scorer.unmatchedDescriptors(["热带水果", "未知风味词"]), ["未知风味词"])
        XCTAssertEqual(scorer.unmatchedDescriptors(["果汁感", "juice-like", "松糖"]), ["松糖"])
        XCTAssertEqual(
            scorer.normalizedCandidate(candidate(
                id: "kiwifruit-aliases",
                descriptors: ["kiwifruit", "猕猴桃", "奇异果", "奇異果"]
            )).preMatchedFamilies,
            ["fruit.tropical"]
        )
        XCTAssertEqual(
            scorer.normalizedCandidate(candidate(
                id: "single-cjk-exact",
                descriptors: ["桃"]
            )).preMatchedFamilies,
            ["fruit.stone"]
        )
        XCTAssertEqual(
            scorer.normalizedCandidate(candidate(
                id: "single-cjk-substring",
                descriptors: ["桃花"]
            )).preMatchedFamilies,
            []
        )
        XCTAssertEqual(
            scorer.normalizedCandidate(candidate(
                id: "lemongrass-not-citrus",
                descriptors: ["柠檬草", "lemongrass"]
            )).preMatchedFamilies,
            ["spice_herbal"]
        )
        let reviewedSellerAliases: [(String, [String])] = [
            ("蜜饯橙皮", ["fruit.citrus"]),
            ("成熟核果", ["fruit.stone"]),
            ("帚石楠", ["floral"]),
            ("马里恩莓", ["fruit.berry"]),
            ("红莓", ["fruit.berry"]),
            ("煎茶", ["tea"]),
            ("水蜜桃莉", ["fruit.stone"]),
            ("Ginger", ["spice_herbal"]),
            ("姜", ["spice_herbal"]),
            ("生姜", ["spice_herbal"]),
            ("黄姜", ["spice_herbal"]),
            ("甜黄姜", ["spice_herbal"]),
            ("Lilac", ["floral"]),
            ("丁香花", ["floral"]),
            ("紫丁香", ["floral"]),
            ("杏儿", ["fruit.stone"]),
        ]
        for (note, expectedFamilies) in reviewedSellerAliases {
            XCTAssertEqual(
                scorer.normalizedCandidate(candidate(
                    id: "reviewed-seller-\(note)",
                    descriptors: [note]
                )).preMatchedFamilies,
                expectedFamilies,
                note
            )
        }

        let scoreComparison = try scorer.compare([
            candidate(id: "without-juiciness", descriptors: ["orange"]),
            candidate(id: "with-juiciness", descriptors: ["orange", "果汁感"]),
        ])
        let scores = Dictionary(uniqueKeysWithValues: scoreComparison.ranking.map { ($0.candidateID, $0) })
        let withoutJuiciness = try XCTUnwrap(scores["without-juiciness"])
        let withJuiciness = try XCTUnwrap(scores["with-juiciness"])
        XCTAssertEqual(withJuiciness.fit, withoutJuiciness.fit)
        XCTAssertEqual(withJuiciness.novelty, withoutJuiciness.novelty)

        let conflictingRemote = BeanExplorerScoreCandidate(
            id: raw.id, roaster: raw.roaster, name: raw.name,
            origin: raw.origin, process: raw.process, descriptors: ["杏仁"],
            isConfirmed: true,
            confirmedFields: raw.confirmedFields,
            fieldProvenance: raw.fieldProvenance,
            preMatchedFamilies: ["fruit.stone"]
        )
        XCTAssertEqual(
            scorer.normalizedCandidate(conflictingRemote).preMatchedFamilies,
            ["cocoa_nut"]
        )

        let invalidRemote = BeanExplorerScoreCandidate(
            id: "invalid-family", roaster: raw.roaster, name: raw.name,
            origin: raw.origin, process: raw.process, descriptors: ["unknown term"],
            isConfirmed: true,
            confirmedFields: raw.confirmedFields,
            fieldProvenance: raw.fieldProvenance,
            preMatchedFamilies: ["invented.family"]
        )
        XCTAssertEqual(
            scorer.exclusionReason(scorer.normalizedCandidate(invalidRemote)),
            "Add at least one seller flavor note recognized by the profile."
        )
        XCTAssertEqual(scorer.normalizedCandidate(invalidRemote).preMatchedFamilies, [])
    }
    
    func testSEYAlignmentWithChineseDescriptors() throws {
        // This test validates the contract: Chinese descriptors normalized to same
        // families as English → same ranking and Novelty ~10 (not 42.5).
        let scorer = try BeanExplorerScorer(profile: loadProfile())
        
        // Mate Matiwos Keramo 74158 Honey: 浆果/热带水果/佛手柑 → berry/tropical/citrus
        let keramo = BeanExplorerScoreCandidate(
            id: "sey_keramo_ethiopia_honey",
            roaster: "SEY",
            name: "Mate Matiwos Keramo 74158 Honey",
            origin: "Ethiopia",
            process: "Honey",
            descriptors: ["浆果", "热带水果", "佛手柑"],
            isConfirmed: true,
            confirmedFields: ["roaster", "name", "origin", "process", "flavor_notes"],
            fieldProvenance: [
                "roaster": .extracted,
                "name": .extracted,
                "origin": .extracted,
                "process": .extracted,
                "flavor_notes": .extracted,
            ],
            unresolvedFields: [],
            preMatchedFamilies: ["fruit.berry", "fruit.tropical", "fruit.citrus"]
        )
        
        // Alejandrina Maytan Kukipata SL9 Washed: 热带水果/草莓/柔和酸质 → tropical/berry
        let sl9 = BeanExplorerScoreCandidate(
            id: "sey_sl9_peru_washed",
            roaster: "SEY",
            name: "Alejandrina Maytan Kukipata SL9 Washed",
            origin: "Peru",
            process: "Washed",
            descriptors: ["热带水果", "草莓", "柔和酸质"],
            isConfirmed: true,
            confirmedFields: ["roaster", "name", "origin", "process", "flavor_notes"],
            fieldProvenance: [
                "roaster": .extracted,
                "name": .extracted,
                "origin": .extracted,
                "process": .extracted,
                "flavor_notes": .extracted,
            ],
            unresolvedFields: [],
            preMatchedFamilies: ["fruit.tropical", "fruit.berry"]
        )
        
        // Susan Meneses Pink Bourbon Washed: 洛神花/蓝莓/手指柠檬 → floral/berry/citrus
        let susan = BeanExplorerScoreCandidate(
            id: "sey_susan_colombia_washed",
            roaster: "SEY",
            name: "Susan Meneses Pink Bourbon Washed",
            origin: "Colombia",
            process: "Washed",
            descriptors: ["洛神花", "蓝莓", "手指柠檬"],
            isConfirmed: true,
            confirmedFields: ["roaster", "name", "origin", "process", "flavor_notes"],
            fieldProvenance: [
                "roaster": .extracted,
                "name": .extracted,
                "origin": .extracted,
                "process": .extracted,
                "flavor_notes": .extracted,
            ],
            unresolvedFields: [],
            preMatchedFamilies: ["floral", "fruit.berry", "fruit.citrus"]
        )
        
        let result = try scorer.compare([keramo, sl9, susan])
        let byID = Dictionary(uniqueKeysWithValues: result.ranking.map { ($0.candidateID, $0) })
        
        // The scorer boundary re-normalizes seller descriptors deterministically instead of
        // trusting caller-supplied family guesses. Chinese-only input now matches English exactly.
        XCTAssertEqual(result.ranking.map(\.candidateID), [
            "sey_keramo_ethiopia_honey",
            "sey_sl9_peru_washed",
            "sey_susan_colombia_washed"
        ])

        XCTAssertEqual(result.bestSupportedMatch.candidateID, "sey_keramo_ethiopia_honey")

        // Continuous novelty with entity-level counts (Honey n=2, Peru n=6, Colombia/Ethiopia/Washed >=8).
        XCTAssertEqual(try XCTUnwrap(byID["sey_keramo_ethiopia_honey"]).novelty, 15.0, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(byID["sey_sl9_peru_washed"]).novelty, 5.0, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(byID["sey_susan_colombia_washed"]).novelty, 0.0, accuracy: 0.1)

        // Empirical Bayes + anti-dilution + entity-deduped Fit scores under Scorer v15.
        XCTAssertEqual(try XCTUnwrap(byID["sey_keramo_ethiopia_honey"]).fit, 68.2, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(byID["sey_sl9_peru_washed"]).fit, 68.0, accuracy: 0.1)
        XCTAssertEqual(try XCTUnwrap(byID["sey_susan_colombia_washed"]).fit, 67.1, accuracy: 0.1)

        XCTAssertEqual(result.fitBands.count, 1)
        XCTAssertTrue(result.fitBands[0].isSimilarFit)
    }

    func testClassifiedFlavorFamiliesHandlesCollidingCaseVariantsWithoutCrashing() throws {
        let scorer = try BeanExplorerScorer(profile: loadProfile())
        let collidingMap: [String: [String]] = [
            "Xylo": ["fruit.berry"],
            "xylo": ["fruit.stone"],
        ]
        let exact = BeanExplorerScoreCandidate(
            id: "exact_case",
            roaster: "Fixture Roaster",
            name: "Exact Case Lot",
            origin: "Ethiopia",
            process: "Washed",
            descriptors: ["Xylo"],
            classifiedFlavorFamilies: collidingMap,
            isConfirmed: true,
            confirmedFields: ["roaster", "name", "origin", "process", "flavor_notes"],
            fieldProvenance: [
                "roaster": .userEntered,
                "name": .userEntered,
                "origin": .userEntered,
                "process": .userEntered,
                "flavor_notes": .userEntered,
            ]
        )
        let normalizedFallback = BeanExplorerScoreCandidate(
            id: "upper_case",
            roaster: "Fixture Roaster",
            name: "Upper Case Lot",
            origin: "Ethiopia",
            process: "Washed",
            descriptors: ["XYLO"],
            classifiedFlavorFamilies: collidingMap,
            isConfirmed: true,
            confirmedFields: ["roaster", "name", "origin", "process", "flavor_notes"],
            fieldProvenance: [
                "roaster": .userEntered,
                "name": .userEntered,
                "origin": .userEntered,
                "process": .userEntered,
                "flavor_notes": .userEntered,
            ]
        )

        let exactScore = try XCTUnwrap(scorer.compare([exact]).ranking.first)
        XCTAssertEqual(exactScore.matchedFamilies, [BeanExplorerScorer.familyDisplayName("fruit.berry")])
        XCTAssertEqual(exactScore.unmatchedDescriptors ?? [], [])

        let fallbackScore = try XCTUnwrap(scorer.compare([normalizedFallback]).ranking.first)
        XCTAssertEqual(fallbackScore.matchedFamilies, [BeanExplorerScorer.familyDisplayName("fruit.stone")])
        XCTAssertEqual(fallbackScore.unmatchedDescriptors ?? [], [])
    }

    private func candidate(
        id: String,
        roaster: String = "Fixture Roaster",
        name: String = "Fixture Coffee",
        origin: String = "Colombia",
        process: String = "Washed",
        descriptors: [String] = ["orange"],
        isConfirmed: Bool = true,
        unresolvedFields: Set<String> = []
    ) -> BeanExplorerScoreCandidate {
        .init(
            id: id,
            roaster: roaster,
            name: name,
            origin: origin,
            process: process,
            descriptors: descriptors,
            isConfirmed: isConfirmed,
            confirmedFields: ["roaster", "name", "origin", "process", "flavor_notes"],
            fieldProvenance: [
                "roaster": .userEntered,
                "name": .userEntered,
                "origin": .userEntered,
                "process": .userEntered,
                "flavor_notes": .userEntered,
            ],
            unresolvedFields: unresolvedFields
        )
    }

    private func loadProfile() throws -> BeanExplorerProfile {
        let repository = repositoryURL
        let url = repository
            .appendingPathComponent("Sources/CoffeeJournalApp/Resources/TasteProfile/profile-prior.json")
        return try BeanExplorerProfile.decode(Data(contentsOf: url))
    }

    private func loadFixtures() throws -> FixtureDocument {
        let url = repositoryURL
            .appendingPathComponent("Sources/CoffeeJournalApp/Resources/TasteProfile/profile-parity-fixtures.json")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(FixtureDocument.self, from: Data(contentsOf: url))
    }

    private var repositoryURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    private func makeCandidate(_ fixture: FixtureCandidate) -> BeanExplorerScoreCandidate {
        makeCandidate(fixture, descriptors: fixture.descriptors)
    }

    private func makeCandidate(
        _ fixture: FixtureCandidate,
        descriptors: [String]?
    ) -> BeanExplorerScoreCandidate {
        BeanExplorerScoreCandidate(
            id: fixture.id,
            roaster: fixture.roaster,
            name: fixture.name,
            farm: fixture.farm ?? "",
            variety: fixture.variety ?? "",
            origin: fixture.origin,
            process: fixture.process,
            descriptors: descriptors ?? fixture.descriptors,
            confirmedFlavorAliases: fixture.confirmedFlavorAliases ?? [:],
            classifiedFlavorFamilies: fixture.classifiedFlavorFamilies ?? [:],
            isConfirmed: fixture.isConfirmed,
            isProvisional: fixture.isProvisional ?? false,
            isMultiOriginBlend: fixture.isMultiOriginBlend ?? false,
            confirmedFields: Set(fixture.confirmedFields),
            fieldProvenance: fixture.fieldProvenance.compactMapValues(BeanExplorerFieldProvenance.init(rawValue:)),
            unresolvedFields: Set(fixture.unresolvedFields),
            preMatchedFamilies: fixture.preMatchedFamilies
        )
    }
}

private struct FixtureDocument: Decodable {
    struct FlavorCase: Decodable {
        let descriptor: String
        let expectedFamilies: [String]
    }
    let flavorCases: [FlavorCase]
    struct SellerIntensityCase: Decodable {
        let descriptor: String
        let dimension: String
    }
    let sellerIntensityCases: [SellerIntensityCase]
    let roasterAliasGroups: [[String]]
    let originAliasGroups: [[String]]
    let scoreCases: [ScoreCase]
    let comparisonCases: [ComparisonCase]
    let eligibilityCases: [EligibilityCase]
    let normalizationCases: [TextCase]
    let roundingCases: [NumberCase]
    let bandCases: [BandCase]
    let bridgeBoundaryCases: [BridgeBoundaryCase]
    let roleCases: [RoleCase]
}

private struct DiscoverAlignmentDocument: Decodable {
    let profileId: String
    let scorerVersion: String
    let candidates: [FixtureCandidate]
    let expected: ExpectedDiscoverAlignment
}

private struct ExpectedDiscoverAlignment: Decodable {
    let ranking: [String]
    let best: String
    let topFitCandidates: [String]
    let frontier: String?
    let excluded: [DiscoverExpectedExclusion]
    let scores: [String: ExpectedDiscoverScore]
    let recommendationReasons: ExpectedRecommendationReasons
    let allCandidateReasons: [String: String]
}

private struct DiscoverExpectedExclusion: Decodable {
    let candidateId: String
    let reason: String
}

private struct ExpectedDiscoverScore: Decodable {
    let fit: Double
    let novelty: Double
    let families: [String]
    let noveltyDimensions: [String]
}

private struct ExpectedRecommendationReasons: Decodable {
    let bestSupportedMatch: String
    let frontierPick: String?
}

private struct FixtureCandidate: Decodable {
    let id: String
    let roaster: String
    let name: String
    let farm: String?
    let variety: String?
    let origin: String
    let process: String
    let descriptors: [String]
    let confirmedFlavorAliases: [String: String]?
    let classifiedFlavorFamilies: [String: [String]]?
    let descriptorsZh: [String]?
    let descriptorsEn: [String]?
    let isConfirmed: Bool
    let isProvisional: Bool?
    let isMultiOriginBlend: Bool?
    let confirmedFields: [String]
    let fieldProvenance: [String: String]
    let unresolvedFields: [String]
    let preMatchedFamilies: [String]?
}

private struct ScoreCase: Decodable {
    let candidate: FixtureCandidate
    let expected: ExpectedScore
}

private struct ExpectedScore: Decodable {
    let fitScore: Double
    let noveltyScore: Double
    let familyLabels: [String]
    let noveltyDimensions: [String]
    let roastStyle: String?
    let rarityHighlights: [String]?
    let recommendationReason: String
}

private struct ComparisonCase: Decodable {
    let candidates: [FixtureCandidate]
    let expectedRanking: [String]
    let expectedBest: String
    let expectedFrontier: String?
    let expectedBands: [[String]]
    let expectedBridges: [String: [ExpectedBridge]]
}

private struct ExpectedBridge: Codable, Equatable {
    let category: String
    let topTierCount: Int
    let observations: Int
}

private struct EligibilityCase: Decodable {
    let candidate: FixtureCandidate
    let expectedReason: String?
}

private struct TextCase: Decodable {
    let input: String
    let expected: String
}

private struct NumberCase: Decodable {
    let input: Double
    let expected: Double
}

private struct BandCase: Decodable {
    let fits: [Double]
    let expected: [[String]]
}

private struct BridgeBoundaryCase: Decodable {
    let topTierCount: Int
    let observations: Int
    let expected: Bool
}

private struct RoleCase: Decodable {
    let rows: [RoleRow]
    let expectedRanking: [String]
    let expectedBest: String
    let expectedFrontier: String?
    let expectedBands: [[String]]
}

private struct RoleRow: Decodable {
    let candidateId: String
    let profileFitScore: Double
    let profileNoveltyScore: Double
    let familiarBridges: [[String: String]]

}
