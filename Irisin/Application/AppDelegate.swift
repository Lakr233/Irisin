//
//  AppDelegate.swift
//  Irisin
//
//  Created by Lakr Aream on 2020/4/17.
//  Copyright © 2020 Lakr Aream. All rights reserved.
//

import UIKit

class AppDelegate: UIResponder, UIApplicationDelegate {
    private let repositoryIndicator = RepositoryUpdateIndicator()

    /// possible fix for some tweak crashing on something isn't my problem actually
    /// -[irisin.AppDelegate window]: unrecognized selector sent to instance
    var window: UIWindow?

    func application(
        _: UIApplication,
        willFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        AppEnvironment.prepare()
        return true
    }

    func application(
        _: UIApplication,
        didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        repositoryIndicator.start()

        // before the first table, label or scene exists
        #if !DEBUG
            UserDefaults.standard.set(false, forKey: "_UIConstraintBasedLayoutLogUnsatisfiable")
        #endif
        adoptInterfaceAppearance()

        AppBootstrap.start()

        adoptAlertAppearance()

        return true
    }

    func applicationWillTerminate(_: UIApplication) {
        UIApplication.gracefullyTerminate()
    }
}
