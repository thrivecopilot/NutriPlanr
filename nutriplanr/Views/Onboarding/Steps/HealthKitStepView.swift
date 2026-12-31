import SwiftUI

struct HealthKitStepView: View {
    @State private var requestID: UUID?
    let onImport: (HealthKitData?) -> Void

    var body: some View {
        VStack(spacing: Spacing.lg) {
            Text("Sync with Apple Health")
                .font(AppTypography.headline())
                .foregroundColor(AppColors.text)

            Text("Import available height, weight, age, and biological sex. You'll review the details and enter anything missing before setting your goals.")
                .font(AppTypography.caption())
                .foregroundColor(AppColors.textSecondary)
                .multilineTextAlignment(.center)

            VStack(spacing: Spacing.md) {
                Image(systemName: "heart.text.square")
                    .font(.system(size: 50))
                    .foregroundColor(AppColors.forestGreen)

                if requestID != nil {
                    ProgressView()
                    Text("Reading available Apple Health data…")
                        .font(AppTypography.body())
                } else {
                    Button(action: requestHealthKitAccess) {
                        Text("Connect Apple Health")
                            .font(AppTypography.body(.semibold))
                            .foregroundColor(.white)
                            .padding(Spacing.md)
                            .frame(maxWidth: .infinity)
                            .background(AppColors.forestGreen)
                            .cornerRadius(CornerRadius.medium)
                    }
                    .buttonStyle(PlainButtonStyle())
                }

            }
            .padding(Spacing.md)
            .background(AppColors.background)
            .cornerRadius(CornerRadius.medium)

            Spacer()
        }
        .onDisappear {
            // Ignore late callbacks after Back or Enter manually.
            requestID = nil
        }
    }

    private func requestHealthKitAccess() {
        guard requestID == nil else { return }
        let id = UUID()
        requestID = id
        let service = HealthKitService()

        service.requestAuthorization { success in
            DispatchQueue.main.async {
                guard requestID == id else { return }
                guard success else {
                    requestID = nil
                    onImport(nil)
                    return
                }

                // A successful permission request says nothing about read access.
                service.fetchUserData { data in
                    DispatchQueue.main.async {
                        guard requestID == id else { return }
                        requestID = nil
                        onImport(data)
                    }
                }
            }
        }
    }
}

#Preview {
    HealthKitStepView(onImport: { _ in })
}
