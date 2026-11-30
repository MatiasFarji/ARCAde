export 'web/workspace_factory.dart'
    if (dart.library.io) 'workspace_factory_io.dart'
    show
        createWorkspace,
        supportsDemoMode,
        readDemoMode,
        saveDemoMode,
        readGuideState,
        saveGuideState;
