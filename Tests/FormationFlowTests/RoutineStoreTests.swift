import Combine
import XCTest
@testable import FormationFlow

@MainActor
final class RoutineStoreTests: XCTestCase {
    var store: RoutineStore!
    private var directory: URL!

    override func setUp() {
        super.setUp()
        // Clear standard UserDefaults to avoid side effects
        UserDefaults.standard.removeObject(forKey: "routine.v1")
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        store = RoutineStore(directory: directory)
    }

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: "routine.v1")
        store = nil
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    func testAddAthlete() {
        XCTAssertTrue(store.routine.roster.isEmpty)

        let initialFormation = store.routine.formations[0]
        XCTAssertTrue(initialFormation.placements.isEmpty)

        let athleteID = store.addAthlete()

        XCTAssertEqual(store.routine.roster.count, 1)
        XCTAssertEqual(store.routine.roster[0].id, athleteID)

        // Ensure athlete was placed in all formations
        XCTAssertEqual(store.routine.formations[0].placements.count, 1)
        XCTAssertEqual(store.routine.formations[0].placements[0].athleteID, athleteID)
    }

    func testAddFormation() {
        XCTAssertEqual(store.routine.formations.count, 1)

        // Setup initial state with an athlete
        let athleteID = store.addAthlete()
        let initialFormationID = store.routine.formations[0].id

        let newFormationID = store.addFormation(after: initialFormationID)

        XCTAssertEqual(store.routine.formations.count, 2)
        XCTAssertEqual(store.routine.formations[1].id, newFormationID)

        // Check transition specs were generated
        XCTAssertEqual(store.routine.transitionSpecs.count, 1)
        XCTAssertEqual(store.routine.transitionSpecs[0].fromFormationID, initialFormationID)
        XCTAssertEqual(store.routine.transitionSpecs[0].toFormationID, newFormationID)
        XCTAssertEqual(store.routine.transitionSpecs[0].athleteTransitions.count, 1)
        XCTAssertEqual(store.routine.transitionSpecs[0].athleteTransitions[0].athleteID, athleteID)
    }

    func testAddFormationDuplicatesPreviousFormation() {
        let athleteID = store.addAthlete()
        let initialFormationID = store.routine.formations[0].id

        store.mutateFormation(id: initialFormationID) { formation in
            formation.notes = "8-count intro"
            formation.placements[0].position = CGPoint(x: 24, y: 18)
        }

        let newFormationID = store.addFormation(after: initialFormationID)

        XCTAssertEqual(store.routine.formations.count, 2)

        guard let duplicated = store.formation(id: newFormationID) else {
            XCTFail("Expected new formation")
            return
        }

        XCTAssertEqual(duplicated.notes, "8-count intro")
        XCTAssertEqual(duplicated.placements.count, 1)
        XCTAssertEqual(duplicated.placements[0].athleteID, athleteID)
        XCTAssertEqual(duplicated.placements[0].position, CGPoint(x: 24, y: 18))
    }


    func testDuplicateRoutine() {
        let athleteID = store.addAthlete()
        let initialFormationID = store.routine.formations[0].id

        // Mutate original formation to ensure properties are copied
        store.mutateFormation(id: initialFormationID) { formation in
            formation.name = "Start Formation"
            formation.notes = "Test notes"
            formation.placements[0].position = CGPoint(x: 15, y: 15)
        }

        // Add a second formation to create a transition spec
        let secondFormationID = store.addFormation(after: initialFormationID)
        store.mutateFormation(id: secondFormationID) { formation in
            formation.placements[0].position = CGPoint(x: 25, y: 25)
        }
        store.mutateAthleteTransition(from: initialFormationID, to: secondFormationID, athleteID: athleteID) { transition in
            transition.moveDelayCounts = 4
        }

        let originalRoutine = store.routine
        XCTAssertEqual(store.workspace.routines.count, 1)

        // Duplicate the routine
        let duplicatedRoutineID = store.duplicateRoutine(id: originalRoutine.id)
        XCTAssertNotNil(duplicatedRoutineID)
        XCTAssertEqual(store.workspace.routines.count, 2)

        let duplicatedRoutine = store.workspace.routines.first { $0.id == duplicatedRoutineID }!

        // Basic properties
        XCTAssertNotEqual(originalRoutine.id, duplicatedRoutine.id)
        XCTAssertNotEqual(originalRoutine.name, duplicatedRoutine.name)
        XCTAssertEqual(duplicatedRoutine.name, "Routine 2")

        // Roster should match exactly (athletes maintain IDs across routines for simplicity)
        XCTAssertEqual(originalRoutine.roster, duplicatedRoutine.roster)

        // Formations should be deep copied (new IDs, same properties)
        XCTAssertEqual(originalRoutine.formations.count, duplicatedRoutine.formations.count)

        for i in 0..<originalRoutine.formations.count {
            let origForm = originalRoutine.formations[i]
            let dupForm = duplicatedRoutine.formations[i]

            XCTAssertNotEqual(origForm.id, dupForm.id, "Formation UUIDs should be regenerated")
            XCTAssertEqual(origForm.name, dupForm.name)
            XCTAssertEqual(origForm.notes, dupForm.notes)
            XCTAssertEqual(origForm.placements, dupForm.placements)
        }

        // Transition specs should be updated with new formation IDs
        XCTAssertEqual(originalRoutine.transitionSpecs.count, duplicatedRoutine.transitionSpecs.count)
        XCTAssertEqual(originalRoutine.transitionSpecs.count, 1)

        let origSpec = originalRoutine.transitionSpecs[0]
        let dupSpec = duplicatedRoutine.transitionSpecs[0]

        XCTAssertNotEqual(origSpec.fromFormationID, dupSpec.fromFormationID)
        XCTAssertNotEqual(origSpec.toFormationID, dupSpec.toFormationID)

        // Verify they map correctly to the duplicated formation IDs
        XCTAssertEqual(dupSpec.fromFormationID, duplicatedRoutine.formations[0].id)
        XCTAssertEqual(dupSpec.toFormationID, duplicatedRoutine.formations[1].id)

        // Verify transition contents are preserved
        XCTAssertEqual(dupSpec.athleteTransitions.count, 1)
        XCTAssertEqual(dupSpec.athleteTransitions[0].athleteID, athleteID)
        XCTAssertEqual(dupSpec.athleteTransitions[0].moveDelayCounts, 4)
    }


    func testDuplicateRoutineInvalidIDReturnsNil() {
        XCTAssertEqual(store.workspace.routines.count, 1)

        let invalidID = UUID()
        let result = store.duplicateRoutine(id: invalidID)

        XCTAssertNil(result)
        XCTAssertEqual(store.workspace.routines.count, 1)
    }

    func testDeleteFormation() {
        let initialFormationID = store.routine.formations[0].id
        let newFormationID = store.addFormation(after: initialFormationID)
        let newFormationID2 = store.addFormation(after: newFormationID)

        XCTAssertEqual(store.routine.formations.count, 3)
        XCTAssertEqual(store.routine.transitionSpecs.count, 2)

        // Delete middle formation
        store.deleteFormation(id: newFormationID)

        XCTAssertEqual(store.routine.formations.count, 2)
        XCTAssertEqual(store.routine.formations[0].id, initialFormationID)
        XCTAssertEqual(store.routine.formations[1].id, newFormationID2)

        // Transition spec should be updated from initial -> newFormationID2
        XCTAssertEqual(store.routine.transitionSpecs.count, 1)
        XCTAssertEqual(store.routine.transitionSpecs[0].fromFormationID, initialFormationID)
        XCTAssertEqual(store.routine.transitionSpecs[0].toFormationID, newFormationID2)
    }

    func testDeleteLastFormationIsPrevented() {
        let initialFormationID = store.routine.formations[0].id

        // Attempt to delete the only formation
        store.deleteFormation(id: initialFormationID)

        // Should recreate a default formation
        XCTAssertEqual(store.routine.formations.count, 1)
        XCTAssertNotEqual(store.routine.formations[0].id, initialFormationID)
        XCTAssertEqual(store.routine.formations[0].name, "Formation 1")
    }

    func testDuplicateFormation() {
        let athleteID = store.addAthlete()
        let initialFormationID = store.routine.formations[0].id

        store.mutateFormation(id: initialFormationID) { formation in
            formation.name = "Original"
            formation.notes = "Test Note"
            formation.placements[0].position = CGPoint(x: 10, y: 10)
        }

        let duplicatedID = store.duplicateFormation(after: initialFormationID)

        XCTAssertEqual(store.routine.formations.count, 2)
        XCTAssertEqual(store.routine.formations[1].id, duplicatedID)

        let duplicatedFormation = store.routine.formations[1]
        XCTAssertNotEqual(duplicatedFormation.name, "Original") // Name should be auto-generated to next available
        XCTAssertEqual(duplicatedFormation.notes, "Test Note")
        XCTAssertEqual(duplicatedFormation.placements[0].position, CGPoint(x: 10, y: 10))
    }

    func testDeleteAthlete() {
        let athleteID1 = store.addAthlete()
        let athleteID2 = store.addAthlete()
        let initialFormationID = store.routine.formations[0].id
        _ = store.addFormation(after: initialFormationID)

        XCTAssertEqual(store.routine.roster.count, 2)
        XCTAssertEqual(store.routine.formations[0].placements.count, 2)
        XCTAssertEqual(store.routine.transitionSpecs[0].athleteTransitions.count, 2)

        // Delete first athlete
        store.deleteAthlete(id: athleteID1)

        XCTAssertEqual(store.routine.roster.count, 1)
        XCTAssertEqual(store.routine.roster[0].id, athleteID2)

        XCTAssertEqual(store.routine.formations[0].placements.count, 1)
        XCTAssertEqual(store.routine.formations[0].placements[0].athleteID, athleteID2)

        XCTAssertEqual(store.routine.transitionSpecs[0].athleteTransitions.count, 1)
        XCTAssertEqual(store.routine.transitionSpecs[0].athleteTransitions[0].athleteID, athleteID2)
    }

    func testDeleteMultipleAthletesReconcilesRosterFormationsAndTransitionsAtomically() {
        let athleteID1 = store.addAthlete()
        let athleteID2 = store.addAthlete()
        let athleteID3 = store.addAthlete()
        let initialFormationID = store.routine.formations[0].id
        let secondFormationID = store.addFormation(after: initialFormationID)

        store.mutateFormation(id: secondFormationID) { formation in
            formation.placements[0].position = CGPoint(x: 11, y: 12)
            formation.placements[1].position = CGPoint(x: 21, y: 22)
            formation.placements[2].position = CGPoint(x: 31, y: 32)
        }
        store.mutateAthleteTransition(from: initialFormationID, to: secondFormationID, athleteID: athleteID2) { transition in
            transition.moveDelayCounts = 2
        }

        store.deleteAthletes(ids: [athleteID1, athleteID3])

        XCTAssertEqual(store.routine.roster.map(\.id), [athleteID2])
        XCTAssertEqual(store.routine.formations.map { $0.placements.map(\.athleteID) }, [[athleteID2], [athleteID2]])
        XCTAssertEqual(store.routine.formations[1].placements[0].position, CGPoint(x: 21, y: 22))
        XCTAssertEqual(store.routine.transitionSpecs.count, 1)
        XCTAssertEqual(store.routine.transitionSpecs[0].athleteTransitions.map(\.athleteID), [athleteID2])
        XCTAssertEqual(store.routine.transitionSpecs[0].athleteTransitions[0].moveDelayCounts, 2)
    }

    func testCreateTransitionStuntGroupPersistsOnTransitionSpec() {
        let athleteID1 = store.addAthlete()
        let athleteID2 = store.addAthlete()
        let athleteID3 = store.addAthlete()
        let startFormationID = store.routine.formations[0].id
        let endFormationID = store.addFormation(after: startFormationID)

        let group = store.createTransitionStuntGroup(
            from: startFormationID,
            to: endFormationID,
            athleteIDs: [athleteID1, athleteID2]
        )

        XCTAssertEqual(group?.athleteIDSet, [athleteID1, athleteID2])
        XCTAssertEqual(
            store.transitionStuntGroup(containing: athleteID1, from: startFormationID, to: endFormationID)?.athleteIDSet,
            [athleteID1, athleteID2]
        )
        XCTAssertNil(store.transitionStuntGroup(containing: athleteID3, from: startFormationID, to: endFormationID))

        store.removeTransitionStuntGroups(containing: [athleteID1], from: startFormationID, to: endFormationID)

        XCTAssertTrue(store.transitionStuntGroups(from: startFormationID, to: endFormationID).isEmpty)
    }

    func testApplyRelativePathWaypointsToStuntGroupPreservesMemberOffsets() {
        let athleteID1 = store.addAthlete()
        let athleteID2 = store.addAthlete()
        let athleteID3 = store.addAthlete()
        let startFormationID = store.routine.formations[0].id
        let endFormationID = store.addFormation(after: startFormationID)

        store.mutateFormation(id: startFormationID) { formation in
            formation.placements[0].position = CGPoint(x: 10, y: 10)
            formation.placements[1].position = CGPoint(x: 14, y: 12)
            formation.placements[2].position = CGPoint(x: 30, y: 30)
        }
        _ = store.createTransitionStuntGroup(
            from: startFormationID,
            to: endFormationID,
            athleteIDs: [athleteID1, athleteID2]
        )

        let anchorWaypoint = PathWaypoint(
            id: UUID(),
            position: CGPoint(x: 20, y: 18),
            isSmooth: true,
            holdDuration: 2
        )
        let startPositions = Dictionary(
            uniqueKeysWithValues: store.renderedAthletes(for: startFormationID).map { ($0.id, $0.position) }
        )

        store.mutateTransitionSpec(from: startFormationID, to: endFormationID) { spec in
            XCTAssertTrue(
                spec.applyRelativePathWaypoints(
                    anchorAthleteID: athleteID1,
                    memberIDs: [athleteID1, athleteID2],
                    anchorWaypoints: [anchorWaypoint],
                    startPositionsByAthleteID: startPositions
                )
            )
        }

        let spec = store.transitionSpec(for: startFormationID, to: endFormationID)
        let anchorPath = spec.athleteTransition(for: athleteID1).pathWaypoints
        let secondPath = spec.athleteTransition(for: athleteID2).pathWaypoints
        let nonMemberPath = spec.athleteTransition(for: athleteID3).pathWaypoints

        XCTAssertEqual(anchorPath.map(\.id), [anchorWaypoint.id])
        XCTAssertEqual(anchorPath.map(\.position), [CGPoint(x: 20, y: 18)])
        XCTAssertEqual(anchorPath.map(\.holdDuration), [2])
        XCTAssertEqual(secondPath.map(\.position), [CGPoint(x: 24, y: 20)])
        XCTAssertEqual(secondPath.map(\.holdDuration), [2])
        XCTAssertNotEqual(secondPath.first?.id, anchorWaypoint.id)
        XCTAssertTrue(nonMemberPath.isEmpty)
    }

    func testDeleteMissingAthleteDoesNotPublishOrMutateRoutine() {
        _ = store.addAthlete()
        let original = store.routine
        var publishCount = 0
        let cancellable = store.objectWillChange.sink {
            publishCount += 1
        }

        store.deleteAthlete(id: UUID())

        XCTAssertEqual(store.routine, original)
        XCTAssertEqual(publishCount, 0)
        _ = cancellable
    }

    func testRoleMutationPublishesAfterRenderedAthletesReflectEveryRole() {
        let athleteID = store.addAthlete()
        let formationID = store.routine.formations[0].id
        XCTAssertEqual(store.renderedAthletes(for: formationID).first?.role, .base)

        for role in AthleteRole.allCases {
            let publishExpectation = expectation(description: "role mutation publishes rendered \(role.rawValue) refresh")
            var observedRoles: [AthleteRole?] = []
            var cancellable: AnyCancellable?
            cancellable = store.objectWillChange.sink { [weak self] _ in
                let renderedRole = self?.store.renderedAthletes(for: formationID).first?.role
                observedRoles.append(renderedRole)
                if renderedRole == role {
                    publishExpectation.fulfill()
                }
            }

            store.mutateRosterAthlete(id: athleteID) { athlete in
                athlete.role = role
            }

            wait(for: [publishExpectation], timeout: 1.0)
            XCTAssertTrue(observedRoles.contains(role), "Expected a post-mutation publish with updated rendered role, observed: \(observedRoles)")
            _ = cancellable
        }
    }

    // MARK: - Keeping transitions

    private func makePair() -> (athlete: UUID, a: UUID, b: UUID) {
        let athlete = store.addAthlete()
        let a = store.routine.formations[0].id
        let b = store.addFormation(after: a)
        store.mutateTransitionSpec(from: a, to: b) { $0.duration = 16 }
        store.mutateAthleteTransition(from: a, to: b, athleteID: athlete) {
            $0.moveDelayCounts = 3
            $0.pathWaypoints = [PathWaypoint(position: CGPoint(x: 5, y: 5))]
        }
        return (athlete, a, b)
    }

    func testInsertingFormationKeepsTransitionIntoNext() {
        let pair = makePair()
        XCTAssertEqual(store.formationIndex(id: store.addFormation(after: pair.a)), 1)
        XCTAssertEqual(store.formationIndex(id: store.duplicateFormation(after: pair.a)), 1)
        XCTAssertEqual(store.routine.formations.last?.id, pair.b)
        let beforeB = store.routine.formations[2].id
        let spec = store.transitionSpec(for: beforeB, to: pair.b)
        XCTAssertEqual(spec.duration, 16)
        XCTAssertEqual(spec.athleteTransition(for: pair.athlete).pathWaypoints.count, 1)
        XCTAssertEqual(spec.athleteTransition(for: pair.athlete).moveDelayCounts, 3)
    }

    func testMovingFormationAwayAndBackKeepsTransition() {
        let pair = makePair()
        store.moveFormationLater(id: pair.a)
        XCTAssertEqual(store.routine.formations.map(\.id), [pair.b, pair.a])
        store.moveFormationEarlier(id: pair.a)
        let spec = store.transitionSpec(for: pair.a, to: pair.b)
        XCTAssertEqual(spec.duration, 16)
        XCTAssertEqual(spec.athleteTransition(for: pair.athlete).pathWaypoints.count, 1)
    }

    // MARK: - Undo

    func testUndoRestoresDeletedAthleteEverywhere() {
        let pair = makePair()
        store.saveNow()
        store.deleteAthletes(ids: [pair.athlete])
        XCTAssertTrue(store.renderedAthletes(for: pair.a).isEmpty)

        XCTAssertNotNil(store.undo())
        XCTAssertEqual(store.renderedAthletes(for: pair.a).map(\.id), [pair.athlete])
        XCTAssertEqual(store.renderedAthletes(for: pair.b).map(\.id), [pair.athlete])
        let spec = store.transitionSpec(for: pair.a, to: pair.b)
        XCTAssertEqual(spec.athleteTransition(for: pair.athlete).pathWaypoints.count, 1)
    }

    func testUndoOnlyRevertsTheLatestStep() {
        let pair = makePair()
        store.saveNow()
        store.beginUndoGesture()
        for x in 1...5 {
            store.mutateFormation(id: pair.a) { $0.placements[0].position = CGPoint(x: x, y: 1) }
        }
        store.saveNow()
        store.mutateTransitionSpec(from: pair.a, to: pair.b) { $0.duration = 4 }

        XCTAssertNotNil(store.undo())
        XCTAssertEqual(store.transitionSpec(for: pair.a, to: pair.b).duration, 16)
        XCTAssertEqual(store.formation(id: pair.a)?.placements[0].position, CGPoint(x: 5, y: 1))

        XCTAssertEqual(store.undo(), [pair.a], "a whole drag is one step")
        XCTAssertNotEqual(store.formation(id: pair.a)?.placements[0].position.y, 1)
    }

    func testPausingMidDragDoesNotSplitTheStep() {
        let pair = makePair()
        store.saveNow()
        let original = store.formation(id: pair.a)!.placements[0].position
        store.beginUndoGesture()
        store.mutateFormation(id: pair.a) { $0.placements[0].position = CGPoint(x: 1, y: 1) }
        let paused = expectation(description: "debounced save")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { paused.fulfill() }
        wait(for: [paused], timeout: 3)
        store.mutateFormation(id: pair.a) { $0.placements[0].position = CGPoint(x: 2, y: 2) }
        store.saveNow()
        store.undo()
        XCTAssertEqual(store.formation(id: pair.a)?.placements[0].position, original)
    }

    func testUndoRestoresDeletedRoutine() {
        let first = store.workspace.activeRoutineID
        let count = store.workspace.routines.count
        let second = store.addRoutine()
        store.saveNow()
        store.deleteRoutine(id: second)
        XCTAssertEqual(store.workspace.activeRoutineID, first)
        store.undo()
        XCTAssertEqual(store.workspace.routines.count, count + 1)
        XCTAssertEqual(store.workspace.activeRoutineID, second)
    }

    func testSwitchingRoutinesIsNotAnUndoStep() {
        let first = store.workspace.activeRoutineID
        _ = store.addRoutine()
        store.saveNow()
        store.undo()
        XCTAssertFalse(store.canUndo)
        store.switchRoutine(id: first)
        store.saveNow()
        XCTAssertFalse(store.canUndo)
    }

    func testClearRoutineEmptiesItInPlaceAndCanBeUndone() {
        let pair = makePair()
        let id = store.routine.id
        let count = store.workspace.routines.count
        store.resetRoutine()
        XCTAssertEqual(store.workspace.routines.count, count)
        XCTAssertEqual(store.routine.id, id)
        XCTAssertTrue(store.routine.roster.isEmpty)
        XCTAssertEqual(store.routine.formations.count, 1)
        store.undo()
        XCTAssertEqual(store.routine.formations.map(\.id), [pair.a, pair.b])
        XCTAssertEqual(store.renderedAthletes(for: pair.a).count, 1)
    }

    // MARK: - Spawning and loading

    func testAddingATeamOneByOneNeverStacksAthletes() {
        for _ in 0..<24 { store.addAthlete() }
        let positions = store.routine.formations[0].placements.map(\.position)
        XCTAssertEqual(PathCalculations.collisionSummary(in: store.renderedAthletes(for: store.routine.formations[0])).count, 0)
        XCTAssertEqual(Set(positions.map { "\($0.x),\($0.y)" }).count, 24)
    }

    func testDamagedSaveFileIsKeptBeforeStartingOver() throws {
        let file = directory.appendingPathComponent("workspace.v2.json")
        store.saveNow()
        let damaged = Data("not json".utf8)
        try damaged.write(to: file)

        let reloaded = RoutineStore(directory: directory)
        XCTAssertTrue(reloaded.didSetAsideUnreadableFile)
        let backups = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("workspace.v2.unreadable-") }
        XCTAssertTrue(try backups.contains { try Data(contentsOf: $0) == damaged })
    }
}
