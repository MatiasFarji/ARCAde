export 'web/workspace_factory.dart'
    if (dart.library.io) 'workspace_factory_io.dart'
    show
        createWorkspace,
        initialInterfaceLanguage,
        supportsDemoMode,
        readDemoMode,
        saveDemoMode,
        readGuideState,
        saveGuideState;
