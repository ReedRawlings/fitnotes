//
//  FitNotesApp.swift
//  FitNotes
//
//  Created by Reed Rawlings on 10/14/25.
//

import SwiftUI
import SwiftData
import CoreData

@main
struct FitNotesApp: App {
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding: Bool = false
    @Environment(\.scenePhase) private var scenePhase

    let sharedModelContainer: ModelContainer = {
        let schema = Schema(versionedSchema: FitNotesSchemaV3.self)

        #if DEBUG
        // One-off: launch a debug build with `-initCloudKitSchema` (Edit Scheme > Run > Arguments)
        // to create every record type and field in the CloudKit Development environment, then
        // deploy it to Production in the CloudKit Console. Not compiled into release builds.
        if ProcessInfo.processInfo.arguments.contains("-initCloudKitSchema") {
            CloudKitSchemaInitializer.run(models: FitNotesSchemaV3.models)
        }
        #endif

        // Use a specific URL for the database to make it easier to manage
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let databaseURL = documentsPath.appendingPathComponent("FitNotes.sqlite")

        let modelConfiguration = ModelConfiguration(
            schema: schema,
            url: databaseURL,
            cloudKitDatabase: CloudSync.isEnabled ? .private(CloudSync.containerIdentifier) : .none
        )

        func makeContainer() throws -> ModelContainer {
            let container = try ModelContainer(
                for: schema,
                migrationPlan: FitNotesMigrationPlan.self,
                configurations: [modelConfiguration]
            )
            let initContext = ModelContext(container)

            #if DEBUG && targetEnvironment(simulator)
            // Seed development demo data the first time if the store is empty. Simulator only, so a
            // debug build on a real phone never uploads demo workouts to the developer's iCloud.
            DevDataSeeder.seedIfNeeded(modelContext: initContext)
            #endif

            // Sync default exercises library (adds new exercises, updates equipment types)
            // Safe to run on every launch - only adds missing exercises
            ExerciseDatabaseService.shared.syncDefaultExercises(modelContext: initContext)

            // Two devices can each create the same default exercise, today's workout or the
            // preferences record before they have synced. Merge any such copies.
            SyncDeduplicator.run(modelContext: initContext)
            return container
        }

        do {
            return try makeContainer()
        } catch {
            // NEVER delete user data. The store could not be opened (e.g. a schema change shipped
            // without a migration stage), so move it aside intact where it can be recovered by a
            // fixed build, then start with an empty store so the app still launches.
            print("ModelContainer creation failed: \(error)")
            let preservedAt = DatabaseRecovery.moveStoreAside(databaseURL)
            print("Preserved unreadable store at: \(preservedAt?.path ?? "<move failed>")")

            do {
                return try makeContainer()
            } catch {
                fatalError("Could not create ModelContainer even after moving the old store aside: \(error)")
            }
        }
    }()
    
    var body: some Scene {
        WindowGroup {
            Group {
                if hasCompletedOnboarding {
                    ContentView()
                } else {
                    OnboardingContainerView()
                        .onReceive(NotificationCenter.default.publisher(for: .onboardingCompleted)) { _ in
                            withAnimation(.standardSpring) {
                                hasCompletedOnboarding = true
                            }
                        }
                }
            }
            // The design is dark-only; without this, sheets and nav titles render dark-on-dark
            // when the phone is in light mode
            .preferredColorScheme(.dark)
            // Pro entitlements and products (StoreKit). Updates the cached flag that decides
            // whether the next launch opens the store with iCloud sync.
            .task { ProStore.shared.start() }
            // Merge copies another device created before the two had synced. Imports arrive in
            // bursts, so wait for them to settle.
            .onReceive(
                NotificationCenter.default.publisher(for: .NSPersistentStoreRemoteChange)
                    .debounce(for: .seconds(3), scheduler: RunLoop.main)
            ) { _ in
                SyncDeduplicator.run(modelContext: sharedModelContainer.mainContext)
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    SyncDeduplicator.run(modelContext: sharedModelContainer.mainContext)
                }
            }
        }
        .modelContainer(sharedModelContainer)
    }
}

// MARK: - Notification for onboarding completion
extension Notification.Name {
    static let onboardingCompleted = Notification.Name("onboardingCompleted")
}

// MARK: - Schema versioning
//
// Every future change to a @Model (added/removed/renamed property, new model) must:
//   1. freeze the current shape of each changed model (and any model whose relationships
//      point at one) as nested types in a new FitNotesSchemaVN file, like SchemaV1.swift,
//   2. add the new version below, append it to `schemas`, and
//   3. add a .lightweight or .custom stage to `stages`.
// Shipping a model change without this means existing users' stores fail to open.

/// The current schema: the live model classes.
/// V2 added Exercise.trackingTypeRaw (reps-only exercises) and
/// RoutineExercise/WorkoutExercise.supersetGroupId (supersets).
/// V3 made every model CloudKit-compatible: no unique constraints, a default on every
/// non-optional attribute, and optional to-many relationships (Routine/Workout.exerciseItems,
/// renamed from `exercises`) with explicit inverses.
enum FitNotesSchemaV3: VersionedSchema {
    static var versionIdentifier = Schema.Version(3, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            Exercise.self,
            Workout.self,
            BodyMetric.self,
            WorkoutExercise.self,
            WorkoutSet.self,
            RoutineExercise.self,
            Routine.self,
            UserPreferences.self,
            FitnessGoal.self
        ]
    }
}

enum FitNotesMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [FitNotesSchemaV1.self, FitNotesSchemaV2.self, FitNotesSchemaV3.self]
    }

    static var stages: [MigrationStage] { [migrateV1toV2, migrateV2toV3] }

    /// Only adds properties with defaults, so a lightweight migration is enough.
    static let migrateV1toV2 = MigrationStage.lightweight(
        fromVersion: FitNotesSchemaV1.self,
        toVersion: FitNotesSchemaV2.self
    )

    /// Drops unique constraints, adds defaults, makes the to-many relationships optional and
    /// renames them (via originalName). No data changes, so lightweight.
    static let migrateV2toV3 = MigrationStage.lightweight(
        fromVersion: FitNotesSchemaV2.self,
        toVersion: FitNotesSchemaV3.self
    )
}

enum DatabaseRecovery {
    /// Moves the SQLite store and its -wal/-shm sidecars into Documents/RecoveredStores/<timestamp>/.
    /// Returns the folder, or nil if nothing could be moved.
    static func moveStoreAside(_ storeURL: URL) -> URL? {
        let fm = FileManager.default
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let folder = storeURL.deletingLastPathComponent()
            .appendingPathComponent("RecoveredStores", isDirectory: true)
            .appendingPathComponent(stamp, isDirectory: true)
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            return nil
        }
        var movedAny = false
        for suffix in ["", "-wal", "-shm"] {
            let source = URL(fileURLWithPath: storeURL.path + suffix)
            guard fm.fileExists(atPath: source.path) else { continue }
            if (try? fm.moveItem(at: source, to: folder.appendingPathComponent(source.lastPathComponent))) != nil {
                movedAny = true
            }
        }
        return movedAny ? folder : nil
    }
}

#if DEBUG
/// Pushes the full SwiftData schema to the CloudKit Development environment.
///
/// SwiftData only creates the record types and fields that a saved record actually uses, so a
/// manual test run can miss some (BodyMetric, or a field that was empty on every record). Those
/// would be missing from the Production schema, and sync would fail for them without an error.
/// This uses a throwaway store in the temporary folder, so the user's real store is never touched.
enum CloudKitSchemaInitializer {
    static func run(models: [any PersistentModel.Type]) {
        guard let model = NSManagedObjectModel.makeManagedObjectModel(for: models) else {
            print("CloudKit schema init: could not build the managed object model")
            return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("CloudKitSchemaInit.sqlite")
        let description = NSPersistentStoreDescription(url: url)
        description.cloudKitContainerOptions = NSPersistentCloudKitContainerOptions(
            containerIdentifier: CloudSync.containerIdentifier
        )
        description.shouldAddStoreAsynchronously = false

        let container = NSPersistentCloudKitContainer(name: "CloudKitSchemaInit", managedObjectModel: model)
        container.persistentStoreDescriptions = [description]
        var loadError: Error?
        container.loadPersistentStores { _, error in loadError = error }
        if let loadError {
            print("CloudKit schema init: store failed to load: \(loadError)")
            return
        }
        do {
            try container.initializeCloudKitSchema()
            print("CloudKit schema init: done. Check the CloudKit Console (Development), then deploy to Production.")
        } catch {
            print("CloudKit schema init failed: \(error)")
        }
        for store in container.persistentStoreCoordinator.persistentStores {
            try? container.persistentStoreCoordinator.remove(store)
        }
        for suffix in ["", "-shm", "-wal"] {
            try? FileManager.default.removeItem(atPath: url.path + suffix)
        }
    }
}
#endif
