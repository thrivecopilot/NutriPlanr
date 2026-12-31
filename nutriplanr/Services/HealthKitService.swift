import Foundation
import HealthKit

// MARK: - HealthKit Service
class HealthKitService {
    
    private let healthStore = HKHealthStore()
    
    // MARK: - Authorization
    func requestAuthorization(completion: @escaping (Bool) -> Void) {
        guard isHealthKitAvailable() else {
            print("HealthKit not available on this device")
            completion(false)
            return
        }
        
        // Only ask for reads; onboarding does not write measurements.
        var typesToRead: Set<HKObjectType> = []
        
        // Safely add types with null checks
        if let heightType = HKObjectType.quantityType(forIdentifier: .height) {
            typesToRead.insert(heightType)
        }
        
        if let bodyMassType = HKObjectType.quantityType(forIdentifier: .bodyMass) {
            typesToRead.insert(bodyMassType)
        }
        
        if let dateOfBirthType = HKObjectType.characteristicType(forIdentifier: .dateOfBirth) {
            typesToRead.insert(dateOfBirthType)
        }
        
        if let biologicalSexType = HKObjectType.characteristicType(forIdentifier: .biologicalSex) {
            typesToRead.insert(biologicalSexType)
        }
        
        // Only proceed if we have types to request
        guard !typesToRead.isEmpty else {
            print("No HealthKit types available for authorization")
            completion(false)
            return
        }
        
        // Request authorization
        healthStore.requestAuthorization(toShare: [], read: typesToRead) { success, error in
            DispatchQueue.main.async {
                if error != nil {
                    completion(false)
                } else {
                    completion(success)
                }
            }
        }
    }
    
    // MARK: - Data Fetching
    
    func fetchHeight(completion: @escaping (Double?) -> Void) {
        guard let heightType = HKObjectType.quantityType(forIdentifier: .height) else {
            completion(nil)
            return
        }
        
        let query = HKSampleQuery(sampleType: heightType, predicate: nil, limit: 1, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]) { _, samples, error in
            guard error == nil, let sample = samples?.first as? HKQuantitySample else {
                completion(nil)
                return
            }
            
            let heightInCm = sample.quantity.doubleValue(for: HKUnit.meterUnit(with: .centi))
            let heightInInches = heightInCm / 2.54 // Convert cm to inches
            completion(heightInInches)
        }
        
        healthStore.execute(query)
    }
    
    func fetchWeight(completion: @escaping (Double?) -> Void) {
        guard let bodyMassType = HKObjectType.quantityType(forIdentifier: .bodyMass) else {
            completion(nil)
            return
        }
        
        let query = HKSampleQuery(sampleType: bodyMassType, predicate: nil, limit: 1, sortDescriptors: [NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)]) { _, samples, error in
            guard error == nil, let sample = samples?.first as? HKQuantitySample else {
                completion(nil)
                return
            }
            
            let weightInKg = sample.quantity.doubleValue(for: HKUnit.gramUnit(with: .kilo))
            let weightInPounds = weightInKg * 2.20462 // Convert kg to pounds
            completion(weightInPounds)
        }
        
        healthStore.execute(query)
    }
    
    func fetchAge(completion: @escaping (Int?) -> Void) {
        do {
            let dateOfBirth = try healthStore.dateOfBirthComponents()
            let calendar = Calendar.current
            let currentDate = Date()
            
            if let birthDate = calendar.date(from: dateOfBirth) {
                let age = calendar.dateComponents([.year], from: birthDate, to: currentDate).year
                completion(age)
            } else {
                completion(nil)
            }
        } catch {
            print("Error fetching age: \(error)")
            completion(nil)
        }
    }
    
    func fetchGender(completion: @escaping (Gender?) -> Void) {
        do {
            let biologicalSex = try healthStore.biologicalSex()
            let gender: Gender?
            
            switch biologicalSex.biologicalSex {
            case .female:
                gender = .female
            case .male:
                gender = .male
            case .other:
                gender = .other
            case .notSet:
                gender = nil
            @unknown default:
                gender = nil
            }
            
            completion(gender)
        } catch {
            print("Error fetching gender: \(error)")
            completion(nil)
        }
    }
    
    // MARK: - Combined Data Fetching
    
    func fetchUserData(completion: @escaping (HealthKitData) -> Void) {
        let group = DispatchGroup()
        var healthData = HealthKitData()
        // The height and weight query callbacks may arrive on different queues.
        let lock = NSLock()
        
        // Fetch height
        group.enter()
        fetchHeight { height in
            lock.lock()
            healthData.height = height
            lock.unlock()
            group.leave()
        }
        
        // Fetch weight
        group.enter()
        fetchWeight { weight in
            lock.lock()
            healthData.weight = weight
            lock.unlock()
            group.leave()
        }
        
        // Fetch age
        group.enter()
        fetchAge { age in
            lock.lock()
            healthData.age = age
            lock.unlock()
            group.leave()
        }
        
        // Fetch gender
        group.enter()
        fetchGender { gender in
            lock.lock()
            healthData.gender = gender
            lock.unlock()
            group.leave()
        }
        
        // When all data is fetched, call completion
        group.notify(queue: .main) {
            completion(healthData)
        }
    }
    
    // MARK: - Health Status
    func isHealthKitAvailable() -> Bool {
        return HKHealthStore.isHealthDataAvailable()
    }
}
