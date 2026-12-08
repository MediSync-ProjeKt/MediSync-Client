part of '../patient_portal_screen.dart';

extension _PatientAiAssistantTab on _PatientPortalScreenState {
  // ------------------ Tab 2: AI Assistant (Ambient Intelligence + RAG) ------------------

  Widget _buildAiAssistantTab() {
    return Column(
      children: [
        // Ambient Active Record Context Bar
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: const BoxDecoration(
            color: AppColors.surfaceSubtle,
            border: Border(bottom: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              const Icon(Icons.link_rounded, size: 16, color: AppColors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _selectedReport != null
                      ? "RAG Grounded in: ${_selectedReport!.reportTitle} (${_selectedReport!.filename})"
                      : "Medical Knowledge Base Active (ADLM / Tietz Clinical Standards)",
                  style: AppTypography.caption.copyWith(color: AppColors.primaryDark, fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(4), border: Border.all(color: AppColors.border)),
                child: const Text("Non-Diagnostic", style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textSecondary)),
              )
            ],
          ),
        ),

        // Conversation History Stream
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
            children: [
              if (_chatHistory.isEmpty) ...[
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Column(
                      children: [
                        Container(
                          width: 56,
                          height: 56,
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSecondary,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Icon(Icons.psychology_outlined, color: AppColors.primaryDark, size: 30),
                        ),
                        const SizedBox(height: 14),
                        const Text("Personal Medical AI Assistant", style: AppTypography.h2),
                        const SizedBox(height: 4),
                        const Text(
                          "RAG-grounded explanations for your lab reports, reference ranges, and specialist guidance.",
                          style: AppTypography.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
                ),
                const Text("Suggested Inquiries", style: AppTypography.sectionHeader),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _promptChip("Book an Appointment", "I want to book an appointment"),
                    _promptChip("Cancel an Appointment", "I wish to cancel my appointment"),
                    _promptChip("Full Report Summary", "Summarize my entire medical report including all values and remarks."),
                    _promptChip("High & Low Values", "Which values in my report are high, low, or out of range and what do they mean?"),
                    _promptChip("Normal Values", "Which values in my report are normal and within reference range?"),
                    _promptChip("Remarks & Notes", "What remarks, notes, or doctor comments are on my report?"),
                    _promptChip("Questions for Doctor", "What questions should I ask my doctor about these results?"),
                    _promptChip("Which specialist should I visit?", "Which specialist doctor should I book an appointment with?"),
                  ],
                ),
              ] else
                ..._chatHistory.map((m) {
                  final isUser = m.role == "user";
                  return Align(
                    alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(16),
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.of(context).size.width >= 840 ? 680 : 520,
                      ),
                      decoration: BoxDecoration(
                        color: isUser ? AppColors.primary : AppColors.surface,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: isUser ? AppColors.primary : AppColors.border, width: 1),
                        boxShadow: const [AppColors.subtleShadow],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!isUser) ...[
                            Row(
                              children: [
                                const Icon(Icons.auto_awesome, size: 14, color: AppColors.primary),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    m.sourceEngine ?? "MediSync Clinical Assistant",
                                    style: AppTypography.caption.copyWith(fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const Divider(height: 16),
                          ],
                          Text(
                            m.content,
                            style: AppTypography.body.copyWith(
                              color: isUser ? Colors.white : AppColors.textPrimary,
                            ),
                          ),
                          if (!isUser && m.parametersCited.isNotEmpty) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: m.parametersCited
                                  .map((param) => Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: AppColors.surfaceSecondary,
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          "Cited: $param",
                                          style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: AppColors.primaryDark),
                                        ),
                                      ))
                                  .toList(),
                            ),
                          ],
                          if (!isUser && m.actionType == _ChatActionType.selectDoctor) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: m.doctorOptions.map((doc) {
                                return ActionChip(
                                  avatar: const Icon(Icons.medical_services_outlined, size: 15, color: AppColors.primaryDark),
                                  label: Text("${doc.name} • ${doc.specialty}"),
                                  backgroundColor: AppColors.surfaceSubtle,
                                  side: const BorderSide(color: AppColors.border),
                                  onPressed: () => _selectChatDoctor(doc),
                                );
                              }).toList(),
                            ),
                          ],
                          if (!isUser && m.actionType == _ChatActionType.selectDate) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ...m.dateOptions.map((d) => ActionChip(
                                      avatar: const Icon(Icons.calendar_today, size: 14, color: AppColors.primaryDark),
                                      label: Text(d),
                                      backgroundColor: AppColors.surfaceSubtle,
                                      side: const BorderSide(color: AppColors.border),
                                      onPressed: () => _selectChatDate(d),
                                    )),
                                ActionChip(
                                  avatar: const Icon(Icons.date_range_rounded, size: 15, color: AppColors.primary),
                                  label: const Text("Pick Custom Date"),
                                  backgroundColor: AppColors.surfaceSecondary,
                                  side: const BorderSide(color: AppColors.primary),
                                  onPressed: () async {
                                    final now = DateTime.now();
                                    final picked = await showDatePicker(
                                      context: context,
                                      initialDate: now,
                                      firstDate: now,
                                      lastDate: now.add(const Duration(days: 90)),
                                    );
                                    if (picked != null && mounted) {
                                      final iso = "${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}";
                                      await _selectChatDate(iso);
                                    }
                                  },
                                ),
                              ],
                            ),
                          ],
                          if (!isUser && m.actionType == _ChatActionType.selectSlot) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: m.slotOptions.map((slot) {
                                final time = slot['time'].toString();
                                final isAvail = slot['available'] == true;
                                return ActionChip(
                                  label: Text(isAvail ? time : "$time (Booked)"),
                                  backgroundColor: isAvail ? AppColors.surfaceSecondary : AppColors.surfaceSubtle,
                                  side: BorderSide(color: isAvail ? AppColors.primary : AppColors.border),
                                  labelStyle: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: isAvail ? AppColors.primaryDark : AppColors.textTertiary,
                                    decoration: isAvail ? null : TextDecoration.lineThrough,
                                  ),
                                  onPressed: isAvail ? () => _selectChatSlot(time) : null,
                                );
                              }).toList(),
                            ),
                          ],
                          if (!isUser && m.actionType == _ChatActionType.selectCancelAppointment) ...[
                            const SizedBox(height: 12),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: m.appointmentOptions.map((appt) {
                                return Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      alignment: Alignment.centerLeft,
                                      foregroundColor: AppColors.critical,
                                      side: const BorderSide(color: AppColors.criticalBorder),
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                    ),
                                    icon: const Icon(Icons.cancel_outlined, size: 16),
                                    label: Text("${appt.doctorName} (${appt.doctorSpecialty}) • ${appt.date} at ${appt.time}"),
                                    onPressed: () => _selectChatCancelAppointment(appt),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                          if (!isUser && m.recommendedDoctor != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceSubtle,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: AppColors.border),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.medical_services_outlined, size: 18, color: AppColors.primary),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          m.recommendedDoctor!['name']?.toString() ?? 'Recommended Specialist',
                                          style: AppTypography.bodyMedium,
                                        ),
                                        Text(
                                          m.recommendedDoctor!['specialty']?.toString() ?? '',
                                          style: AppTypography.caption,
                                        ),
                                      ],
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () {
                                      final recId = m.recommendedDoctor!['id']?.toString();
                                      if (recId != null && _doctors.any((d) => d.id == recId)) {
                                        _refresh(() => _selectedDoctorId = recId);
                                        _loadDoctorSlots(recId, _selectedDate);
                                      }
                                      _refresh(() => _currentIndex = 2);
                                    },
                                    child: const Text("Book Visit", style: TextStyle(fontWeight: FontWeight.bold)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
              if (_isChatLoading)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: AppColors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(width: 16, height: 16, child: CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2)),
                        SizedBox(width: 10),
                        Text("Retrieving verified context & analyzing indicators...", style: AppTypography.caption),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),

        // Persistent Quick Question Suggestions Strip
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: const BoxDecoration(
            color: AppColors.surfaceSubtle,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _promptChip("📅 Book Appointment", "I want to book an appointment"),
                _promptChip("❌ Cancel Appointment", "I wish to cancel my appointment"),
                _promptChip("📋 Full Summary", "Summarize my entire medical report including all values and remarks."),
                const SizedBox(width: 8),
                _promptChip("🔴 High & Low Values", "Which values in my report are high or low and what do they mean?"),
                const SizedBox(width: 8),
                _promptChip("🟢 Normal Values", "Which values in my report are within the normal reference range?"),
                const SizedBox(width: 8),
                _promptChip("📝 Remarks & Notes", "What remarks, notes, or doctor comments are on my report?"),
                const SizedBox(width: 8),
                _promptChip("❓ Questions for Doctor", "What questions should I ask my doctor about my report?"),
                const SizedBox(width: 8),
                _promptChip("🩺 Which Doctor?", "Which specialist doctor should I book an appointment with?"),
              ],
            ),
          ),
        ),

        // Input & Voice Action Bar
        Container(
          padding: const EdgeInsets.all(14),
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: [
              IconButton(
                icon: Icon(
                  _isVoiceProcessing ? Icons.mic : Icons.mic_none_outlined,
                  color: _isVoiceProcessing ? AppColors.critical : AppColors.primary,
                ),
                tooltip: _isVoiceProcessing ? "Listening..." : "Speak medical question",
                onPressed: _isVoiceProcessing ? null : _listenAndSendVoiceQuery,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _chatMsgCtrl,
                  decoration: InputDecoration(
                    hintText: _isVoiceProcessing
                        ? "Listening... speak now"
                        : "Ask about your lab indicators or doctor appointments...",
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  ),
                  onSubmitted: _sendChatMessage,
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                style: IconButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                onPressed: () => _sendChatMessage(_chatMsgCtrl.text),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _promptChip(String label, String fullQuery) {
    return ActionChip(
      label: Text(label),
      backgroundColor: AppColors.surface,
      side: const BorderSide(color: AppColors.border),
      labelStyle: AppTypography.caption.copyWith(color: AppColors.textPrimary),
      onPressed: () => _sendChatMessage(fullQuery),
    );
  }

}
