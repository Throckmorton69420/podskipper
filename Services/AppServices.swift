import Foundation
import SwiftData
import UIKit

/// Everything that works on the library, given it once (`LaunchSetup`), before the first screen's own steps or a
/// background window's work. Nothing here may need a screen: iOS can start the app with none (Pass 93).
@MainActor
enum AppServices {
    static func start(container: ModelContainer, settings: AppSettings) async {
        let context = container.mainContext
        // Before anything can bring other devices' changes in.
        CloudSync.shared.settings = settings
        // One directory listing, before anything can ask an
        // episode whether it is downloaded.
        FileIndex.loadIfNeeded()
        NetworkStatus.shared.start()
        NowPlayingActivityController.shared.start()
        // Counts and catalogue indexing, in their own background
        // context — see `LibraryIndex`.
        LibraryIndexStatus.shared.configure(container: container)

        // Only does anything under the screenshot launch argument.
        // Without it the workflow photographs an empty library and
        // never reaches the screens worth reviewing.
        await DemoData.seed(into: context)
        await DemoData.seedHLSDemo(into: context)
        DemoData.seedExternalDrive()
        ModelBench.shared.seedDemoHistoryIfAsked(engines: [
            ("reader", "PodSkipper reader"),
            (CoreAIQwen3.benchmarkID(for: CoreAIModelLibrary.shared.selectedID), "Core AI"),
            (ModelStore.shared.selected.id, ModelStore.shared.selected.name)])

        ProcessingPipeline.shared.configure(context: context, settings: settings)
        FeedPublisher.shared.configure(context: context)
        // So Siri and Shortcuts act on the same objects the
        // screens are watching, not a detached second copy.
        AppLibrary.use(context)
        WidgetPublisher.shared.setNeedsUpdate()
        PlayerEngine.shared.configure(settings: settings)
        PlayerEngine.shared.queueProvider = { current in
            NextUpProvider.next(in: context, after: current)
        }
        PlayerEngine.shared.upcomingProvider = { current, limit in
            NextUpProvider.upcoming(in: context, after: current, limit: limit)
        }
        // Autoplay moving on to an episode whose ads have not been
        // found asks the same question a tap does — when someone
        // can see it. In the background there is no sheet to show,
        // and a countdown the app may be suspended half way
        // through would stall playback between episodes, so it
        // just plays.
        PlayerEngine.shared.autoplayRouter = { next in
            if UIApplication.shared.applicationState == .active {
                PlayCoordinator.play(next, settings: settings,
                                     pipeline: .shared, reason: .autoplay)
            } else {
                PlayerEngine.shared.load(next, autoplay: true)
            }
        }
        // Quietly get the next episode or two ready in the
        // background while this one plays. `enqueueBackground`
        // never pre-empts a job someone is watching, so this cannot
        // make a deliberate "Find Ads" wait behind a speculative
        // one.
        PlayerEngine.shared.preprocessProvider = { _ in
            PrepareAhead.shared.refresh()
            _ = ModelBench.shared  // notes a model that got the app closed last time
        }
        PrepareAhead.shared.configure(context: context, settings: settings)
        PublishQueue.shared.configure(context: context)
        AppRouter.shared.libraryReady = true
        // What the Lock Screen shows while a job carries on after
        // you leave the app: the publish queue if it is working,
        // otherwise whatever is finding ads.
        BackgroundWork.shared.status = {
            if let queued = PublishQueue.shared.snapshot { return queued }
            let pipeline = ProcessingPipeline.shared
            // Only his own jobs are shown on the Lock Screen and
            // carried on: continued processing is for work a
            // person started.
            if pipeline.isRunning, pipeline.currentOrigin == .user {
                return .init(title: pipeline.currentEpisodeTitle ?? "Finding ads",
                             subtitle: (pipeline.batchLabel.map { $0 + " · " } ?? "") + pipeline.stage.label,
                             fraction: pipeline.overallFraction,
                             completed: pipeline.batchCompleted,
                             jobs: max(1, pipeline.batchTotal))
            }
            let publisher = FeedPublisher.shared
            if publisher.isPublishing {
                return .init(title: publisher.currentEpisodeTitle ?? "Publishing",
                             subtitle: "Publishing · \(publisher.stage.label)",
                             fraction: publisher.overallFraction)
            }
            return nil
        }
        BackgroundWork.shared.moreToCome = {
            let pipeline = ProcessingPipeline.shared
            return pipeline.waitingToProcess != nil || !pipeline.unfinishedJobs.isEmpty
                || PublishQueue.shared.snapshot != nil
        }
        PlayerEngine.shared.sessionRecorder = { session in
            context.insert(session)
            context.saveOrReport()
        }
    }
}
