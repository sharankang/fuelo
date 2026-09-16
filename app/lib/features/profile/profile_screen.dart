import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/api_client.dart';
import '../../api/models.dart';
import '../../state/providers.dart';
import '../../widgets/states.dart';

/// S1. Serves both onboarding and later edits from Settings, which is why it
/// takes [isOnboarding] rather than existing twice.
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key, this.isOnboarding = false});

  final bool isOnboarding;

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

const _activityLevels = {
  'sedentary': 'Sedentary, little or no exercise',
  'light': 'Light, exercise 1 to 3 days a week',
  'moderate': 'Moderate, exercise 3 to 5 days a week',
  'active': 'Active, exercise 6 to 7 days a week',
  'very_active': 'Very active, hard exercise or a physical job',
};

const _goals = {
  'lose': 'Lose weight',
  'maintain': 'Maintain weight',
  'gain': 'Gain weight',
  'build_muscle': 'Build muscle',
};

const _diets = {
  'vegan': 'Vegan',
  'veg': 'Vegetarian',
  'egg': 'Eggetarian',
  'non_veg': 'Everything',
};

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _age = TextEditingController();
  final _height = TextEditingController();
  final _weight = TextEditingController();

  String _sex = 'female';
  String _activity = 'moderate';
  String _goal = 'maintain';
  String _diet = 'non_veg';

  bool _busy = false;
  bool _prefilled = false;
  String? _error;
  Targets? _targets;

  @override
  void dispose() {
    _age.dispose();
    _height.dispose();
    _weight.dispose();
    super.dispose();
  }

  void _prefill(Profile profile) {
    if (_prefilled) return;
    _prefilled = true;
    _age.text = '${profile.age}';
    _height.text = profile.heightCm.toStringAsFixed(0);
    _weight.text = profile.weightKg.toStringAsFixed(0);
    _sex = profile.sex;
    _activity = profile.activityLevel;
    _goal = profile.goal;
    _diet = profile.dietaryPreference ?? 'non_veg';
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final envelope = await ref.read(apiClientProvider).saveProfile(
            Profile(
              age: int.parse(_age.text),
              sex: _sex,
              heightCm: double.parse(_height.text),
              weightKg: double.parse(_weight.text),
              activityLevel: _activity,
              goal: _goal,
              dietaryPreference: _diet,
            ),
          );
      ref.invalidate(profileProvider);
      ref.invalidate(recommendationsProvider);
      ref.invalidate(statsProvider);
      if (!mounted) return;
      setState(() => _targets = envelope.targets);
      if (widget.isOnboarding) {
        ref.read(authProvider.notifier).markProfileComplete();
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Profile saved')));
      }
    } on ApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _number(String? value, String label, double min, double max) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return 'Enter your $label';
    final parsed = double.tryParse(text);
    if (parsed == null) return 'Enter $label as a number';
    if (parsed < min || parsed > max) {
      return 'Enter a $label between ${min.toStringAsFixed(0)} and ${max.toStringAsFixed(0)}';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final existing = ref.watch(profileProvider);
    existing.whenData((envelope) {
      if (envelope.profile != null) _prefill(envelope.profile!);
      _targets ??= envelope.targets;
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isOnboarding ? 'Set up your profile' : 'Profile'),
        automaticallyImplyLeading: !widget.isOnboarding,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.isOnboarding)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    'Fuelo uses these to work out your daily calorie and macro '
                    'targets. You can change them later.',
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: Theme.of(context).colorScheme.outline),
                  ),
                ),
              TextFormField(
                controller: _age,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Age', border: OutlineInputBorder()),
                validator: (v) => _number(v, 'age', 13, 100),
              ),
              const SizedBox(height: 16),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'female', label: Text('Female')),
                  ButtonSegment(value: 'male', label: Text('Male')),
                ],
                selected: {_sex},
                onSelectionChanged: (s) => setState(() => _sex = s.first),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _height,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Height in cm', border: OutlineInputBorder()),
                validator: (v) => _number(v, 'height', 100, 250),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _weight,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                    labelText: 'Weight in kg', border: OutlineInputBorder()),
                validator: (v) => _number(v, 'weight', 25, 300),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _activity,
                isExpanded: true,
                decoration: const InputDecoration(
                    labelText: 'Activity level', border: OutlineInputBorder()),
                items: [
                  for (final entry in _activityLevels.entries)
                    DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                ],
                onChanged: (v) => setState(() => _activity = v ?? _activity),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _goal,
                isExpanded: true,
                decoration: const InputDecoration(
                    labelText: 'Goal', border: OutlineInputBorder()),
                items: [
                  for (final entry in _goals.entries)
                    DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                ],
                onChanged: (v) => setState(() => _goal = v ?? _goal),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _diet,
                isExpanded: true,
                decoration: const InputDecoration(
                    labelText: 'Diet', border: OutlineInputBorder()),
                items: [
                  for (final entry in _diets.entries)
                    DropdownMenuItem(value: entry.key, child: Text(entry.value)),
                ],
                onChanged: (v) => setState(() => _diet = v ?? _diet),
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.onErrorContainer)),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy ? null : _save,
                child: _busy
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(widget.isOnboarding ? 'Save and continue' : 'Save'),
              ),
              if (_targets != null) ...[
                const SizedBox(height: 28),
                Text('Your daily targets',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: MacroRow(
                      calories: _targets!.calories,
                      proteinG: _targets!.proteinG.toDouble(),
                      carbsG: _targets!.carbsG.toDouble(),
                      fatG: _targets!.fatG.toDouble(),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
