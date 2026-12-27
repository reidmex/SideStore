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
    
    // iOS 26+ shrinks the floating tab bar to fit its items, so we draw our own while tabs are hidden.
    private var fixedWidthTabBar: UIView?
    private var badgeObservations: [NSKeyValueObservation] = []
    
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
        recordNavigationController.tabBarItem.title = "Records"
        recordNavigationController.tabBarItem.image = UIImage(systemName: "clock.arrow.circlepath")
        #endif
        
        let browseNavigationController = self.viewControllers![Tab.browse.rawValue] as! UINavigationController
        browseNavigationController.tabBarItem.image = UIImage(systemName: "bag")
        
        let sourcesNavigationController = self.viewControllers![Tab.sources.rawValue] as! UINavigationController
        self.sourcesViewController = sourcesNavigationController.viewControllers.first as? SourcesViewController

        self.allTabViewControllers = self.viewControllers!
        self.arrangeTabs()
        self.selectTab(.myApps)
        
        self.badgeObservations = self.allTabViewControllers.map { viewController in
            viewController.tabBarItem.observe(\.badgeValue) { [weak self] _, _ in
                DispatchQueue.main.async { self?.updateFixedWidthTabBar() }
            }
        }
    }
    
    override func viewDidLayoutSubviews()
    {
        super.viewDidLayoutSubviews()
        self.updateFixedWidthTabBar()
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
        
        self.updateFixedWidthTabBar()
        #endif
    }
    
    func selectTab(_ tab: Tab)
    {
        self.loadViewIfNeeded()
        self.selectedViewController = self.allTabViewControllers[tab.rawValue]
        self.updateFixedWidthTabBar()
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

private extension TabBarController
{
    func updateFixedWidthTabBar()
    {
        #if compiler(>=6.2) && !os(tvOS)
        guard #available(iOS 26.0, *) else { return }
        
        // iPad shows its tab bar at the top, so leave it alone.
        guard UIDevice.current.userInterfaceIdiom == .phone, UserDefaults.standard.hideSourcesAndBrowse else {
            if self.fixedWidthTabBar != nil
            {
                self.fixedWidthTabBar?.removeFromSuperview()
                self.fixedWidthTabBar = nil
                self.tabBar.alpha = 1
                self.tabBar.isUserInteractionEnabled = true
                self.tabBar.accessibilityElementsHidden = false
            }
            return
        }
        
        let bar = (self.fixedWidthTabBar as? FixedWidthTabBar) ?? self.makeFixedWidthTabBar()
        
        // Keep the system bar in the hierarchy (invisible) so content keeps its bottom safe area.
        self.tabBar.alpha = 0
        self.tabBar.isUserInteractionEnabled = false
        self.tabBar.accessibilityElementsHidden = true
        
        bar.isHidden = self.tabBar.isHidden
        bar.tintColor = self.tabBar.tintColor
        bar.update(items: (self.viewControllers ?? []).map { $0.tabBarItem },
                   selectedIndex: self.selectedIndex)
        self.view.bringSubviewToFront(bar)
        #endif
    }
    
    #if compiler(>=6.2) && !os(tvOS)
    @available(iOS 26.0, *)
    func makeFixedWidthTabBar() -> FixedWidthTabBar
    {
        let bar = FixedWidthTabBar()
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.selectionHandler = { [weak self] index in
            guard let self, let viewControllers = self.viewControllers, viewControllers.indices.contains(index) else { return }
            
            if index == self.selectedIndex
            {
                // Match the system behavior when tapping the current tab.
                (viewControllers[index] as? UINavigationController)?.popToRootViewController(animated: true)
            }
            else
            {
                self.selectedIndex = index
                self.updateFixedWidthTabBar()
            }
        }
        self.view.addSubview(bar)
        
        // Same metrics as the system bar with all five tabs on iPhone.
        let screenSize = UIScreen.main.bounds.size
        NSLayoutConstraint.activate([
            bar.centerXAnchor.constraint(equalTo: self.view.centerXAnchor),
            bar.widthAnchor.constraint(equalToConstant: min(screenSize.width, screenSize.height) - 42),
            bar.heightAnchor.constraint(equalToConstant: 62),
            bar.bottomAnchor.constraint(equalTo: self.view.bottomAnchor, constant: -21),
        ])
        
        self.fixedWidthTabBar = bar
        return bar
    }
    #endif
}

#if compiler(>=6.2) && !os(tvOS)
@available(iOS 26.0, *)
private final class FixedWidthTabBar: UIView
{
    var selectionHandler: ((Int) -> Void)?
    
    private let stackView = UIStackView()
    
    override init(frame: CGRect)
    {
        super.init(frame: frame)
        
        let effect = UIGlassEffect()
        effect.isInteractive = true
        
        let glassView = UIVisualEffectView(effect: effect)
        glassView.cornerConfiguration = .capsule()
        glassView.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(glassView)
        
        self.stackView.distribution = .fillEqually
        self.stackView.translatesAutoresizingMaskIntoConstraints = false
        glassView.contentView.addSubview(self.stackView)
        
        NSLayoutConstraint.activate([
            glassView.leadingAnchor.constraint(equalTo: self.leadingAnchor),
            glassView.trailingAnchor.constraint(equalTo: self.trailingAnchor),
            glassView.topAnchor.constraint(equalTo: self.topAnchor),
            glassView.bottomAnchor.constraint(equalTo: self.bottomAnchor),
            
            self.stackView.leadingAnchor.constraint(equalTo: glassView.contentView.leadingAnchor, constant: 4),
            self.stackView.trailingAnchor.constraint(equalTo: glassView.contentView.trailingAnchor, constant: -4),
            self.stackView.topAnchor.constraint(equalTo: glassView.contentView.topAnchor, constant: 4),
            self.stackView.bottomAnchor.constraint(equalTo: glassView.contentView.bottomAnchor, constant: -4),
        ])
    }
    
    required init?(coder: NSCoder)
    {
        fatalError("init(coder:) has not been implemented")
    }
    
    func update(items: [UITabBarItem], selectedIndex: Int)
    {
        while self.stackView.arrangedSubviews.count > items.count
        {
            self.stackView.arrangedSubviews.last?.removeFromSuperview()
        }
        
        while self.stackView.arrangedSubviews.count < items.count
        {
            let index = self.stackView.arrangedSubviews.count
            let button = UIButton(type: .system, primaryAction: UIAction { [weak self] _ in
                self?.selectionHandler?(index)
            })
            self.stackView.addArrangedSubview(button)
        }
        
        for (index, (item, view)) in zip(items, self.stackView.arrangedSubviews).enumerated()
        {
            guard let button = view as? UIButton else { continue }
            let isSelected = (index == selectedIndex)
            
            var configuration = UIButton.Configuration.plain()
            configuration.image = item.image
            configuration.imagePlacement = .top
            configuration.imagePadding = 2
            configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
            configuration.contentInsets = .zero
            configuration.attributedTitle = AttributedString(item.title ?? "", attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 10, weight: .semibold)]))
            configuration.baseForegroundColor = isSelected ? self.tintColor : .label
            configuration.cornerStyle = .capsule
            configuration.background.backgroundColor = isSelected ? .tertiarySystemFill : .clear
            button.configuration = configuration
            
            button.accessibilityTraits = isSelected ? [.button, .selected] : .button
            button.accessibilityValue = item.badgeValue
            self.setBadge(item.badgeValue, on: button)
        }
    }
    
    private func setBadge(_ value: String?, on button: UIButton)
    {
        let tag = 1001
        let existingLabel = button.viewWithTag(tag) as? UILabel
        
        guard let value else {
            existingLabel?.removeFromSuperview()
            return
        }
        
        let label = existingLabel ?? {
            let label = UILabel()
            label.tag = tag
            label.font = .systemFont(ofSize: 12, weight: .semibold)
            label.textColor = .white
            label.textAlignment = .center
            label.backgroundColor = .systemRed
            label.layer.cornerRadius = 9
            label.layer.masksToBounds = true
            label.translatesAutoresizingMaskIntoConstraints = false
            button.addSubview(label)
            
            NSLayoutConstraint.activate([
                label.centerXAnchor.constraint(equalTo: button.centerXAnchor, constant: 14),
                label.topAnchor.constraint(equalTo: button.topAnchor, constant: 2),
                label.heightAnchor.constraint(equalToConstant: 18),
                label.widthAnchor.constraint(greaterThanOrEqualToConstant: 18),
            ])
            return label
        }()
        
        label.text = value
        button.bringSubviewToFront(label)
    }
}
#endif
