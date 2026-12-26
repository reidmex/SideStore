//
//  TabBarController.swift
//  AltStore
//
//  Created by Riley Testut on 9/19/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

@preconcurrency import UIKit

extension TabBarController
{
    static let tabVisibilityDidChangeNotification = Notification.Name("io.sidestore.TabVisibilityDidChange")
    
    // Raw values match the order of the view controllers in Main.storyboard, not the on-screen order.
    fileprivate enum Tab: Int, CaseIterable
    {
        case news
        case sources
        case browse
        case myApps
        case settings
    }
}

final class TabBarController: UITabBarController
{
    private var initialSegue: (identifier: String, sender: Any?)?
    
    private var _viewDidAppear = false
    
    private var sourcesViewController: SourcesViewController!
    
    // All tabs in storyboard order. Hidden tabs are retained here.
    private var allTabViewControllers: [UIViewController] = []
    
    required init?(coder aDecoder: NSCoder)
    {
        super.init(coder: aDecoder)
        
        NotificationCenter.default.addObserver(self, selector: #selector(TabBarController.importApp(_:)), name: AppDelegate.importAppDeepLinkNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(TabBarController.presentSources(_:)), name: AppDelegate.addSourceDeepLinkNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(TabBarController.openErrorLog(_:)), name: ToastView.openErrorLogNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(TabBarController.updateTabVisibility(_:)), name: TabBarController.tabVisibilityDidChangeNotification, object: nil)
    }
    
    override func viewDidLoad() 
    {
        super.viewDidLoad()
        debugLog("[TabBarController] viewDidLoad()")
        
        #if !os(tvOS)
        // The News tab is replaced by the refresh history.
        let recordNavigationController = self.viewControllers![Tab.news.rawValue] as! UINavigationController
        recordNavigationController.viewControllers = [RecordViewController()]
        recordNavigationController.tabBarItem.title = "Record"
        recordNavigationController.tabBarItem.image = UIImage(systemName: "clock.arrow.circlepath")
        #endif
        
        let browseNavigationController = self.viewControllers![Tab.browse.rawValue] as! UINavigationController
        browseNavigationController.tabBarItem.image = UIImage(systemName: "bag")
        
        let sourcesNavigationController = self.viewControllers![Tab.sources.rawValue] as! UINavigationController
        self.sourcesViewController = sourcesNavigationController.viewControllers.first as? SourcesViewController

        self.allTabViewControllers = self.viewControllers!
        self.arrangeTabs()
        self.selectTab(.myApps)
    }
    
    override func viewDidAppear(_ animated: Bool)
    {
        super.viewDidAppear(animated)
        debugLog("[TabBarController] viewDidAppear() — TabBarController is now visible")
        
        _viewDidAppear = true
        
        if let (identifier, sender) = self.initialSegue
        {
            self.initialSegue = nil
            self.performSegue(withIdentifier: identifier, sender: sender)
        }
    }
    
    override func performSegue(withIdentifier identifier: String, sender: Any?)
    {
        guard _viewDidAppear else {
            self.initialSegue = (identifier, sender)
            return
        }
        
        super.performSegue(withIdentifier: identifier, sender: sender)
    }
}

extension TabBarController
{
    @objc func presentSources(_ sender: Any)
    {
        // May be called before the view has loaded (e.g. launching from a deep link).
        self.loadViewIfNeeded()
        
        if let presentedViewController = self.presentedViewController
        {
            presentedViewController.dismiss(animated: true) {
                self.presentSources(sender)
            }
            
            return
        }
                
        if let notification = (sender as? Notification), let sourceURL = notification.userInfo?[AppDelegate.addSourceDeepLinkURLKey] as? URL
        {
            self.sourcesViewController?.deepLinkSourceURL = sourceURL
        }
        
        #if !os(tvOS)
        // Adding or viewing sources was explicitly requested, so reveal the hidden tabs.
        if UserDefaults.standard.hideSourcesAndBrowse
        {
            UserDefaults.standard.hideSourcesAndBrowse = false
            self.arrangeTabs()
        }
        #endif
        
        self.selectTab(.sources)
    }
}

private extension TabBarController
{
    func arrangeTabs()
    {
        #if !os(tvOS)
        var tabs: [Tab] = [.myApps, .sources, .browse, .news, .settings] // .news is shown as "Record"
        if UserDefaults.standard.hideSourcesAndBrowse
        {
            tabs.removeAll { $0 == .sources || $0 == .browse }
        }
        
        let selected = self.selectedViewController
        self.setViewControllers(tabs.map { self.allTabViewControllers[$0.rawValue] }, animated: false)
        
        if let selected, self.viewControllers?.contains(selected) == true
        {
            self.selectedViewController = selected
        }
        #endif
    }
    
    func selectTab(_ tab: Tab)
    {
        self.loadViewIfNeeded()
        self.selectedViewController = self.allTabViewControllers[tab.rawValue]
    }
    
    @objc func updateTabVisibility(_ notification: Notification)
    {
        self.arrangeTabs()
    }
    
    @objc func importApp(_ notification: Notification)
    {
        self.selectTab(.myApps)
    }

    @objc func openErrorLog(_ notification: Notification)
    {
        self.selectTab(.settings)
    }
}
