//
//  RecordViewController.swift
//  SideStore
//

#if !os(tvOS)
@preconcurrency import UIKit
import CoreData

/// History of manual and background refreshes.
final class RecordViewController: UITableViewController
{
    private var attempts = [RefreshAttempt]()
    
    init()
    {
        super.init(style: .insetGrouped)
        self.navigationItem.title = "Refresh Records"
    }
    
    required init?(coder: NSCoder)
    {
        fatalError("init(coder:) is not supported")
    }
    
    override func viewDidLoad()
    {
        super.viewDidLoad()
        
        self.view.backgroundColor = .altBackground
        self.tableView.register(UITableViewCell.self, forCellReuseIdentifier: "Cell")
        self.tableView.allowsSelection = false
        
        NotificationCenter.default.addObserver(self, selector: #selector(contextDidSave), name: .NSManagedObjectContextDidSave, object: nil)
    }
    
    override func viewWillAppear(_ animated: Bool)
    {
        super.viewWillAppear(animated)
        self.reload()
    }
    
    @objc nonisolated private func contextDidSave()
    {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.viewIfLoaded?.window != nil else { return }
            self.reload()
        }
    }
    
    private func reload()
    {
        guard DatabaseManager.shared.isStarted else { return }
        
        let request = RefreshAttempt.fetchRequest() as NSFetchRequest<RefreshAttempt>
        request.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false)]
        request.returnsObjectsAsFaults = false
        request.shouldRefreshRefetchedObjects = true
        self.attempts = (try? DatabaseManager.shared.viewContext.fetch(request)) ?? []
        
        let label = UILabel()
        label.text = "No Refresh Records"
        label.textColor = .secondaryLabel
        label.textAlignment = .center
        self.tableView.backgroundView = self.attempts.isEmpty ? label : nil
        
        self.tableView.reloadData()
    }
    
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int
    {
        return self.attempts.count
    }
    
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell
    {
        let cell = tableView.dequeueReusableCell(withIdentifier: "Cell", for: indexPath)
        let attempt = self.attempts[indexPath.row]
        
        var content = UIListContentConfiguration.subtitleCell()
        content.text = (attempt.isSuccess ? "Success" : "Not Successful") + " · " + DateFormatter.localizedString(from: attempt.date, dateStyle: .medium, timeStyle: .short)
        content.textProperties.color = attempt.isSuccess ? .refreshGreen : .refreshRed
        content.secondaryText = attempt.errorDescription
        content.secondaryTextProperties.color = .secondaryLabel
        content.secondaryTextProperties.numberOfLines = 0
        cell.contentConfiguration = content
        
        return cell
    }
}
#endif
