part of '../patient_portal_screen.dart';

extension _PatientDoctorsTab on _PatientPortalScreenState {
  // ------------------ Tab 3: Doctors & Visits (Layman Search, Filters & Real-Time Slots) ------------------

  List<Doctor> get _filteredDoctors {
    final q = _docSearchCtrl.text.trim().toLowerCase();
    final now = DateTime.now();
    const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final todayDay = weekdays[now.weekday - 1];
    final todayDate = "${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}";

    return _doctors.where((doc) {
      if (_selectedSpecialtyFilter == 'Available Today') {
        final isTodayAvail = doc.availableDays.contains(todayDay) && !doc.offDates.contains(todayDate);
        if (!isTodayAvail) return false;
      } else if (_selectedSpecialtyFilter != 'All') {
        if (doc.specialty != _selectedSpecialtyFilter) return false;
      }

      if (q.isEmpty) return true;
      if (doc.name.toLowerCase().contains(q) ||
          doc.specialty.toLowerCase().contains(q) ||
          doc.hospital.toLowerCase().contains(q)) {
        return true;
      }

      // Layman language matching
      final specLower = doc.specialty.toLowerCase();
      for (final entry in _PatientPortalScreenState._laymanSpecialtyKeywords.entries) {
        if (specLower.contains(entry.key)) {
          if (entry.value.any((kw) => q.contains(kw) || kw.contains(q))) {
            return true;
          }
        }
      }
      return false;
    }).toList();
  }

  Future<void> _pickAppointmentDate() async {
    final now = DateTime.now();
    final initial = DateTime.tryParse(_selectedDate) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(now) ? now : initial,
      firstDate: now,
      lastDate: now.add(const Duration(days: 90)),
    );
    if (picked != null && mounted) {
      final formatted = "${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}";
      _refresh(() => _selectedDate = formatted);
      if (_selectedDoctorId != null) {
        await _loadDoctorSlots(_selectedDoctorId!, formatted);
      }
    }
  }

  Future<void> _requestCancellation(Appointment appt) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Request Cancellation", style: AppTypography.h3),
        content: Text(
          "Request cancellation for your appointment with ${appt.doctorName} on ${appt.date} at ${appt.time}?",
          style: AppTypography.bodySmall,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text("Keep")),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.critical),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Request Cancel"),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    final ok = await ApiService.updateAppointmentStatus(appt.id, "Cancellation Requested");
    if (!mounted) return;
    if (ok) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Cancellation requested. Waiting for doctor confirmation."),
          backgroundColor: AppColors.warning,
        ),
      );
      final appts = await ApiService.getAppointmentsOrNull(patientName: _patientNameCtrl.text.trim());
      if (mounted && appts != null) {
        _refresh(() => _appointments = appts);
      }
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Could not submit cancellation request."), backgroundColor: AppColors.critical),
      );
    }
  }

  Future<void> _openBookAppointmentPage() async {
    await _refreshDoctorsList();
    if (_selectedDoctorId != null) {
      await _loadDoctorSlots(_selectedDoctorId!, _selectedDate);
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setPageState) {
            final filteredDocs = _filteredDoctors;
            final specialties = <String>{'All', 'Available Today', ..._doctors.map((d) => d.specialty)}.toList();

            return Scaffold(
              backgroundColor: AppColors.background,
              appBar: AppBar(
                backgroundColor: AppColors.surface,
                elevation: 0,
                title: const Text("Book Appointment", style: AppTypography.h3),
              ),
              body: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Find a Specialist (Name, Specialization, Layman Symptoms + Filters)
                        AppCard(
                          variant: CardVariant.standard,
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(Icons.search_rounded, color: AppColors.primary, size: 20),
                                  const SizedBox(width: 8),
                                  const Expanded(child: Text("Find a Specialist", style: AppTypography.h3)),
                                  IconButton(
                                    icon: const Icon(Icons.refresh_rounded, size: 18, color: AppColors.primary),
                                    tooltip: "Refresh doctors",
                                    onPressed: () async {
                                      await _refreshDoctorsList();
                                      setPageState(() {});
                                    },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                "Search by doctor name, specialization, or symptoms (e.g. heart, sugar, thyroid, breathing, skin):",
                                style: AppTypography.bodySmall,
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _docSearchCtrl,
                                onChanged: (_) => setPageState(() {}),
                                decoration: InputDecoration(
                                  hintText: "Try 'chest pain', 'sugar', 'Cardiology', or doctor name...",
                                  prefixIcon: const Icon(Icons.search_rounded, size: 18),
                                  suffixIcon: _docSearchCtrl.text.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(Icons.clear_rounded, size: 18),
                                          onPressed: () {
                                            _docSearchCtrl.clear();
                                            setPageState(() {});
                                          },
                                        )
                                      : null,
                                ),
                              ),
                              const SizedBox(height: 12),
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  children: specialties.map((spec) {
                                    final sel = _selectedSpecialtyFilter == spec;
                                    return Padding(
                                      padding: const EdgeInsets.only(right: 8),
                                      child: FilterChip(
                                        label: Text(spec),
                                        selected: sel,
                                        onSelected: (_) {
                                          _refresh(() => _selectedSpecialtyFilter = spec);
                                          setPageState(() {});
                                        },
                                        selectedColor: AppColors.surfaceSecondary,
                                        backgroundColor: AppColors.surfaceSubtle,
                                        checkmarkColor: AppColors.primaryDark,
                                        side: BorderSide(color: sel ? AppColors.primary : AppColors.border),
                                        labelStyle: AppTypography.caption.copyWith(
                                          color: sel ? AppColors.primaryDark : AppColors.textSecondary,
                                          fontWeight: sel ? FontWeight.w700 : FontWeight.w500,
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                              const SizedBox(height: 14),
                              if (filteredDocs.isEmpty)
                                const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 12),
                                  child: Text("No doctors match your search or filter.", style: AppTypography.bodySmall),
                                )
                              else
                                ...filteredDocs.map((doc) {
                                  final isPaired = _pairings.any((p) => p.doctorId == doc.id);
                                  final isSelected = _selectedDoctorId == doc.id;
                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 10),
                                    padding: const EdgeInsets.all(12),
                                    decoration: BoxDecoration(
                                      color: isSelected ? AppColors.surfaceSecondary.withValues(alpha: 0.35) : AppColors.surface,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(color: isSelected ? AppColors.primary : AppColors.border, width: isSelected ? 1.5 : 1),
                                    ),
                                    child: InkWell(
                                      onTap: () async {
                                        _refresh(() => _selectedDoctorId = doc.id);
                                        setPageState(() {});
                                        await _loadDoctorSlots(doc.id, _selectedDate);
                                        setPageState(() {});
                                      },
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 40,
                                            height: 40,
                                            decoration: BoxDecoration(
                                              color: AppColors.surfaceSecondary,
                                              borderRadius: BorderRadius.circular(10),
                                            ),
                                            child: const Icon(Icons.medical_services_outlined, color: AppColors.primaryDark, size: 20),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(doc.name, style: AppTypography.bodyMedium),
                                                Text("${doc.specialty} • ${doc.qualification}", style: AppTypography.bodySmall),
                                                Text(
                                                  "${doc.availableDays.join(', ')} • ${doc.availableTime}",
                                                  style: AppTypography.caption.copyWith(fontSize: 10, color: AppColors.primaryDark),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (isPaired)
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                              decoration: BoxDecoration(color: AppColors.surfaceSecondary, borderRadius: BorderRadius.circular(6)),
                                              child: const Text("Paired", style: TextStyle(color: AppColors.primaryDark, fontSize: 11, fontWeight: FontWeight.bold)),
                                            )
                                          else
                                            OutlinedButton(
                                              style: OutlinedButton.styleFrom(
                                                visualDensity: VisualDensity.compact,
                                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                              ),
                                              onPressed: () async {
                                                await _pairWithDoctor(doc);
                                                setPageState(() {});
                                              },
                                              child: const Text("Pair"),
                                            ),
                                        ],
                                      ),
                                    ),
                                  );
                                }),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),

                        // Real-Time Slot Booking Card
                        AppCard(
                          variant: CardVariant.standard,
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  Icon(Icons.calendar_month_outlined, color: AppColors.primary, size: 20),
                                  SizedBox(width: 8),
                                  Text("Select Date & Live Time Slot", style: AppTypography.h3),
                                ],
                              ),
                              const SizedBox(height: 14),
                              DropdownButtonFormField<String>(
                                initialValue: _doctors.any((d) => d.id == _selectedDoctorId) ? _selectedDoctorId : null,
                                decoration: const InputDecoration(labelText: "Selected Physician"),
                                items: _doctors
                                    .map((d) => DropdownMenuItem(value: d.id, child: Text("${d.name} (${d.specialty})")))
                                    .toList(),
                                onChanged: (val) async {
                                  if (val != null) {
                                    _refresh(() => _selectedDoctorId = val);
                                    setPageState(() {});
                                    await _loadDoctorSlots(val, _selectedDate);
                                    setPageState(() {});
                                  }
                                },
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      onPressed: () async {
                                        await _pickAppointmentDate();
                                        setPageState(() {});
                                      },
                                      icon: const Icon(Icons.date_range_rounded, size: 18),
                                      label: Text("Date: $_selectedDate"),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  IconButton(
                                    icon: const Icon(Icons.sync_rounded, color: AppColors.primary),
                                    tooltip: "Refresh live slots",
                                    onPressed: _selectedDoctorId == null
                                        ? null
                                        : () async {
                                            await _loadDoctorSlots(_selectedDoctorId!, _selectedDate);
                                            setPageState(() {});
                                          },
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              const Text("Available Time Slots", style: AppTypography.sectionHeader),
                              const SizedBox(height: 8),
                              if (_isLoadingSlots)
                                const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator(color: AppColors.primary)))
                              else if (!_slotsAvailable && _doctorSlots.isEmpty)
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: AppColors.warningLight,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(color: AppColors.warningBorder),
                                  ),
                                  child: Text(
                                    _slotsReason ?? "Doctor is unavailable on $_selectedDate",
                                    style: AppTypography.bodySmall.copyWith(color: AppColors.warning, fontWeight: FontWeight.w600),
                                  ),
                                )
                              else
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: _doctorSlots.map((slot) {
                                    final time = slot['time'].toString();
                                    final isAvail = slot['available'] == true;
                                    final isSel = _selectedTime == time && isAvail;
                                    return ChoiceChip(
                                      label: Text(isAvail ? time : "$time (Booked)"),
                                      selected: isSel,
                                      onSelected: isAvail
                                          ? (_) {
                                              _refresh(() => _selectedTime = time);
                                              setPageState(() {});
                                            }
                                          : null,
                                      selectedColor: AppColors.primary,
                                      disabledColor: AppColors.surfaceSubtle,
                                      labelStyle: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: !isAvail
                                            ? AppColors.textTertiary
                                            : (isSel ? Colors.white : AppColors.textPrimary),
                                        decoration: isAvail ? null : TextDecoration.lineThrough,
                                      ),
                                    );
                                  }).toList(),
                                ),
                              const SizedBox(height: 14),
                              TextField(
                                controller: _reasonCtrl,
                                decoration: const InputDecoration(labelText: "Consultation Reason / Clinical Symptoms"),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _tokenCtrl,
                                decoration: const InputDecoration(labelText: "Attached Medical Vault Token (Optional)"),
                              ),
                              const SizedBox(height: 16),
                              Builder(
                                builder: (_) {
                                  final hasSameDayActive = _appointments.any((a) =>
                                      a.doctorId == _selectedDoctorId &&
                                      a.date == _selectedDate &&
                                      a.status != 'Cancelled');
                                  return Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      if (hasSameDayActive) ...[
                                        Container(
                                          padding: const EdgeInsets.all(12),
                                          margin: const EdgeInsets.only(bottom: 12),
                                          decoration: BoxDecoration(
                                            color: AppColors.warningLight,
                                            borderRadius: BorderRadius.circular(10),
                                            border: Border.all(color: AppColors.warningBorder),
                                          ),
                                          child: Text(
                                            "You already have an active appointment with this doctor on $_selectedDate. Only one active appointment per doctor per day is allowed.",
                                            style: AppTypography.caption.copyWith(color: AppColors.warning, fontWeight: FontWeight.w600),
                                          ),
                                        ),
                                      ],
                                      ElevatedButton(
                                        onPressed: (!hasSameDayActive && !_isBooking && _selectedTime != null && _selectedDoctorId != null)
                                            ? () async {
                                                setPageState(() {});
                                                await _bookAppointment();
                                                if (ctx.mounted) {
                                                  setPageState(() {});
                                                  Navigator.pop(ctx);
                                                }
                                              }
                                            : null,
                                        child: Center(
                                          child: _isBooking
                                              ? const SizedBox(
                                                  width: 18,
                                                  height: 18,
                                                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                                )
                                              : const Text("Confirm Consultation Appointment"),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildDoctorsAndVisitsTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Doctors Header + Prominent Book Appointment Button
          AppCard(
            variant: CardVariant.sage,
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.medical_services_outlined, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 14),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("Doctors & Appointments", style: AppTypography.h3),
                      SizedBox(height: 2),
                      Text("View your scheduled visits or book a new consultation", style: AppTypography.bodySmall),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                ElevatedButton.icon(
                  onPressed: _openBookAppointmentPage,
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                  label: const Text("Book Appointment"),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Scheduled Clinical Appointments (Primary View)
          AppCard(
            variant: CardVariant.standard,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text("Your Scheduled Appointments", style: AppTypography.h3),
                    IconButton(
                      icon: const Icon(Icons.refresh_rounded, size: 18, color: AppColors.primary),
                      tooltip: "Refresh appointments",
                      onPressed: () async {
                        final appts = await ApiService.getAppointmentsOrNull(
                          patientUid: _activeUid,
                          patientName: _patientNameCtrl.text.trim(),
                        );
                        await _refreshVaultReportsSilent();
                        if (mounted && appts != null) {
                          _refresh(() => _appointments = appts);
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_appointmentsError != null)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.criticalLight,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.criticalBorder),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.cloud_off_rounded, size: 18, color: AppColors.critical),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _appointmentsError!,
                            style: AppTypography.bodySmall.copyWith(color: AppColors.critical),
                          ),
                        ),
                        TextButton(
                          onPressed: _loadAllPatientData,
                          child: const Text("Retry"),
                        ),
                      ],
                    ),
                  ),
                if (_appointments.isEmpty && _appointmentsError == null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: Column(
                      children: [
                        const Icon(Icons.event_available_outlined, size: 32, color: AppColors.primary),
                        const SizedBox(height: 8),
                        const Text(
                          "No appointments scheduled yet.",
                          style: AppTypography.bodyMedium,
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          "Tap 'Book Appointment' above to search specialists and reserve a live slot.",
                          style: AppTypography.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _openBookAppointmentPage,
                          icon: const Icon(Icons.calendar_month_outlined, size: 16),
                          label: const Text("Book Appointment"),
                        ),
                      ],
                    ),
                  )
                else ...[
                  () {
                    final activeAppts = _appointments.where((a) => a.statusEnum.isActive).toList();
                    final pastAppts = _appointments.where((a) => !a.statusEnum.isActive).toList();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (activeAppts.isNotEmpty) ...[
                          Text(
                            "Upcoming & Active (${activeAppts.length})",
                            style: AppTypography.sectionHeader,
                          ),
                          const SizedBox(height: 10),
                          ResponsiveTwoColumnGrid(
                            children: activeAppts.map((a) => _buildPatientAppointmentCard(a, isPast: false)).toList(),
                          ),
                        ] else
                          const Padding(
                            padding: EdgeInsets.only(bottom: 12),
                            child: Text("No upcoming appointments.", style: AppTypography.bodySmall),
                          ),
                        if (pastAppts.isNotEmpty) ...[
                          const Divider(height: 28),
                          Row(
                            children: [
                              const Icon(Icons.history_rounded, size: 18, color: AppColors.primaryDark),
                              const SizedBox(width: 6),
                              Text(
                                "Past Appointments (${pastAppts.length})",
                                style: AppTypography.sectionHeader,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            "Tap a completed visit to view all reviewed documents, remarks, and prescriptions in one folder.",
                            style: AppTypography.caption,
                          ),
                          const SizedBox(height: 10),
                          ResponsiveTwoColumnGrid(
                            children: pastAppts.map((a) => _buildPatientAppointmentCard(a, isPast: true)).toList(),
                          ),
                        ],
                      ],
                    );
                  }(),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Paired Doctors Summary
          if (_pairings.isNotEmpty)
            AppCard(
              variant: CardVariant.standard,
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text("Your Paired Physicians", style: AppTypography.h3),
                  const SizedBox(height: 10),
                  ..._pairings.map((p) => Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.handshake_outlined, size: 18, color: AppColors.primary),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(p.doctorName, style: AppTypography.bodyMedium),
                                  Text(p.specialty, style: AppTypography.caption),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(color: AppColors.surfaceSecondary, borderRadius: BorderRadius.circular(6)),
                              child: Text(p.status, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.primaryDark)),
                            ),
                          ],
                        ),
                      )),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPatientAppointmentCard(Appointment a, {required bool isPast}) {
    final card = Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.doctorName, style: AppTypography.bodyMedium),
                const SizedBox(height: 2),
                Text("${a.doctorSpecialty} • ${a.date} at ${a.time}", style: AppTypography.bodySmall),
                if (a.reason.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text("Reason: ${a.reason}", style: AppTypography.caption),
                  ),
                if (!isPast && a.statusEnum.isActive)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      ),
                      icon: const Icon(Icons.qr_code_2_rounded, size: 15),
                      label: const Text("Share Medical Data with Doctor", style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                      onPressed: () async {
                        final res = await ApiService.createAppointmentShareToken(a.id);
                        if (!mounted) return;
                        if (!res.isOk || res.data == null) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(res.error ?? "Unable to generate share pass"),
                              backgroundColor: AppColors.critical,
                            ),
                          );
                          return;
                        }
                        final token = res.data!['share_token']?.toString() ?? '';
                        final payload = res.data!['qr_payload']?.toString() ?? token;
                        await showShareQrDialog(
                          context,
                          title: "Share Medical Data",
                          subtitle: "Valid for 15 minutes • Only ${a.doctorName} can scan this pass",
                          qrPayload: payload,
                          shareToken: token,
                        );
                      },
                    ),
                  ),
                if (isPast)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      children: [
                        const Icon(Icons.folder_special_outlined, size: 14, color: AppColors.primary),
                        const SizedBox(width: 4),
                        Text(
                          "Open Visit Folder & Rx Summary",
                          style: AppTypography.caption.copyWith(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: a.status == 'Cancelled'
                      ? AppColors.criticalLight
                      : (a.status == 'Cancellation Requested'
                          ? AppColors.warningLight
                          : (a.status == 'Completed' ? AppColors.successLight : AppColors.surfaceSecondary)),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  a.status,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                    color: a.status == 'Cancelled'
                        ? AppColors.critical
                        : (a.status == 'Cancellation Requested'
                            ? AppColors.warning
                            : (a.status == 'Completed' ? AppColors.success : AppColors.primaryDark)),
                  ),
                ),
              ),
              if (!isPast && a.status != 'Cancelled' && a.status != 'Completed' && a.status != 'Cancellation Requested') ...[
                const SizedBox(height: 6),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: AppColors.critical,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  ),
                  onPressed: () => _requestCancellation(a),
                  child: const Text("Request Cancel", style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                ),
              ],
            ],
          ),
        ],
      ),
    );

    if (!isPast) return card;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => VisitSummaryScreen(
              appointment: a,
              vaultReports: _vaultReports,
            ),
          ),
        );
      },
      child: card,
    );
  }
}
