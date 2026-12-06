class DoctorDirectoryProfile {
  final String id;
  final String name;
  final String specialty;
  final String subspecialty;
  final String doctorType;
  final String qualification;
  final String hospital;
  final String hospitalId;
  final String avatar;
  final int experienceYears;
  final int consultationFeeInr;
  final int consultationDurationMinutes;
  final List<String> languages;
  final List<String> availableDays;
  final String availableTime;
  final List<String> offDates;
  final bool isVerified;
  final bool canPair;
  final bool canBook;

  const DoctorDirectoryProfile({
    required this.id,
    required this.name,
    required this.specialty,
    this.subspecialty = '',
    required this.doctorType,
    this.qualification = '',
    this.hospital = '',
    this.hospitalId = '',
    this.avatar = '',
    this.experienceYears = 0,
    required this.consultationFeeInr,
    this.consultationDurationMinutes = 15,
    this.languages = const [],
    this.availableDays = const [],
    this.availableTime = '',
    this.offDates = const [],
    this.isVerified = false,
    this.canPair = false,
    this.canBook = false,
  });

  /// Creates a directory profile from the directory API response.
  ///
  /// The parser accepts absent optional fields so the directory can be
  /// introduced without requiring existing doctor records to be rewritten.
  factory DoctorDirectoryProfile.fromJson(Map<String, dynamic> json) {
    List<String> readStringList(dynamic value) {
      if (value is! List) return const [];
      return value.map((item) => item.toString()).toList(growable: false);
    }

    int readInt(dynamic value, {int fallback = 0}) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse(value?.toString() ?? '') ?? fallback;
    }

    return DoctorDirectoryProfile(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      specialty: json['specialty']?.toString() ?? '',
      subspecialty: json['subspecialty']?.toString() ?? '',
      doctorType: json['doctor_type']?.toString() ?? 'specialist',
      qualification: json['qualification']?.toString() ?? '',
      hospital: json['hospital']?.toString() ?? '',
      hospitalId: json['hospital_id']?.toString() ?? '',
      avatar: json['avatar']?.toString() ?? '',
      experienceYears: readInt(json['experience_years']),
      consultationFeeInr: readInt(json['consultation_fee_inr']),
      consultationDurationMinutes:
          readInt(json['consultation_duration_minutes'], fallback: 15),
      languages: readStringList(json['languages']),
      availableDays: readStringList(json['available_days']),
      availableTime: json['available_time']?.toString() ?? '',
      offDates: readStringList(json['off_dates']),
      isVerified: json['is_verified'] == true,
      canPair: json['can_pair'] == true,
      canBook: json['can_book'] == true,
    );
  }

  /// Serializes the profile using the backend's snake_case field names.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'specialty': specialty,
      'subspecialty': subspecialty,
      'doctor_type': doctorType,
      'qualification': qualification,
      'hospital': hospital,
      'hospital_id': hospitalId,
      'avatar': avatar,
      'experience_years': experienceYears,
      'consultation_fee_inr': consultationFeeInr,
      'consultation_duration_minutes': consultationDurationMinutes,
      'languages': languages,
      'available_days': availableDays,
      'available_time': availableTime,
      'off_dates': offDates,
      'is_verified': isVerified,
      'can_pair': canPair,
      'can_book': canBook,
    };
  }

  /// Convenient display value for the patient-facing directory.
  String get consultationFeeLabel => '₹$consultationFeeInr';
}
