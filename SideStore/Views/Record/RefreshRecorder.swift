//
//  RefreshRecorder.swift
//  SideStore
//

import CoreData

/// Writes one RefreshAttempt per refresh batch, listing the outcome of every app.
enum RefreshRecorder
{
    private static let limit = 200
    
    /// Saved before the refresh starts, so a run killed mid-way still shows up.
    static func begin(_ apps: [InstalledApp]) -> (id: String, names: [String: String])
    {
        let id = UUID().uuidString
        var names = [String: String]()
        for app in apps
        {
            app.managedObjectContext?.performAndWait { names[app.bundleIdentifier] = app.name }
        }
        
        let lines = names.values.sorted().map { "⏳ \($0): no result (in progress or interrupted)" }
        save(id: id, isSuccess: false, details: lines.joined(separator: "\n"))
        
        return (id, names)
    }
    
    static func finish(_ record: (id: String, names: [String: String]), results: [String: Result<InstalledApp, Error>])
    {
        var isSuccess = true
        var lines = [String]()
        
        for (bundleID, name) in record.names.sorted(by: { $0.value < $1.value })
        {
            switch results[bundleID]
            {
            case .success(let app)?:
                var expiration: Date?
                app.managedObjectContext?.performAndWait { expiration = app.expirationDate }
                let suffix = expiration.map { " (expires \(DateFormatter.localizedString(from: $0, dateStyle: .short, timeStyle: .short)))" } ?? ""
                lines.append("✅ \(name)\(suffix)")
                
            case .failure(let error)?:
                isSuccess = false
                lines.append("❌ \(name): \(error.localizedDescription)")
                
            case nil:
                isSuccess = false
                lines.append("❌ \(name): no result")
            }
        }
        
        save(id: record.id, isSuccess: isSuccess, details: lines.joined(separator: "\n"))
    }
    
    private static func save(id: String, isSuccess: Bool, details: String)
    {
        let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
        context.performAndWait {
            let request = RefreshAttempt.fetchRequest() as NSFetchRequest<RefreshAttempt>
            request.predicate = NSPredicate(format: "identifier == %@", id)
            
            let attempt = (try? context.fetch(request))?.first ?? RefreshAttempt(identifier: id, result: .success([:]), context: context)
            attempt.isSuccess = isSuccess
            attempt.errorDescription = details
            
            // Drop the oldest records.
            let old = RefreshAttempt.fetchRequest() as NSFetchRequest<RefreshAttempt>
            old.sortDescriptors = [NSSortDescriptor(key: "date", ascending: false)]
            old.fetchOffset = limit
            old.includesPendingChanges = false
            (try? context.fetch(old))?.forEach { context.delete($0) }
            
            do { try context.save() }
            catch { debugLog("[RefreshRecorder] Failed to save: \(error.localizedDescription)") }
        }
    }
}
