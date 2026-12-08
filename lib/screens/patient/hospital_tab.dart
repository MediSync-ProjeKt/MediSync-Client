part of '../patient_portal_screen.dart';

extension _PatientHospitalTab on _PatientPortalScreenState {
  // ------------------ Tab 4: Hospital Client (Layer 3) ------------------

  Widget _buildHospitalClientTab() {
    if (_pairedHospital == null && _hospitalPairings.isEmpty) {
      return SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: AppCard(
          variant: CardVariant.standard,
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Icon(Icons.apartment_outlined, size: 42, color: AppColors.primary),
              const SizedBox(height: 12),
              const Text("No Hospital Paired Yet", style: AppTypography.h3),
              const SizedBox(height: 6),
              const Text(
                "Once you pair with a participating hospital or receive an official lab delivery, your MRN and department directory will appear here.",
                style: AppTypography.bodySmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _loadAllPatientData,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: const Text("Check Hospital Status"),
              ),
            ],
          ),
        ),
      );
    }

    final hosp = _pairedHospital;
    final mrn = _hospitalPairings.isNotEmpty ? _hospitalPairings.first.mrn : 'Pending Assignment';

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Paired Hospital Profile Card
          AppCard(
            variant: CardVariant.sage,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          const Icon(Icons.apartment_rounded, color: AppColors.primaryDark, size: 26),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(hosp?.name ?? _hospitalPairings.first.hospitalName, style: AppTypography.h2),
                                const Text("Verified Institutional Healthcare Client", style: AppTypography.caption),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6)),
                      child: const Text("Paired Hub", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: AppColors.primaryDark)),
                    ),
                  ],
                ),
                const Divider(height: 20),
                Text(
                  "Patient Medical Record Number (MRN): $mrn",
                  style: AppTypography.h3.copyWith(color: AppColors.primaryDark),
                ),
                const SizedBox(height: 4),
                const Text(
                  "Official pathology, radiology, and discharge documentation issued by this hospital are synchronized into your Centralized Vault.",
                  style: AppTypography.bodySmall,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Clinical Departments
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("Hospital Clinical Services & Facilities", style: AppTypography.h3),
                const SizedBox(height: 12),
                ...(_pairedHospital?.departments ?? [
                  "Comprehensive Diagnostics & Laboratory",
                  "Cardiovascular Institute",
                  "Endocrine & Metabolic Clinic",
                  "Pulmonary & Respiratory Care",
                  "Internal Medicine & Acute Care"
                ]).map((dept) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          const Icon(Icons.check_circle_outline_rounded, size: 16, color: AppColors.primary),
                          const SizedBox(width: 10),
                          Expanded(child: Text(dept, style: AppTypography.bodyMedium)),
                        ],
                      ),
                    )),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Hospital Assistance & Emergency Contact
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("Hospital Contact & Patient Support", style: AppTypography.h3),
                const SizedBox(height: 8),
                Text("Inpatient Helpline: ${_pairedHospital?.phone ?? '+1 (800) 555-0100'}", style: AppTypography.bodyMedium),
                const SizedBox(height: 2),
                Text("Address: ${_pairedHospital?.address ?? '100 Healthcare Boulevard, Metro District'}", style: AppTypography.bodySmall),
                const SizedBox(height: 10),
                const Text(
                  "Reports delivered directly by hospital pathology are accessible anytime in your Centralized Medical Vault tab.",
                  style: AppTypography.caption,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
