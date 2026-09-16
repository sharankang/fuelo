import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'config.dart';

void main() => runApp(const FueloApp());

class FueloApp extends StatelessWidget {
  const FueloApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Fuelo',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E7D32)),
        useMaterial3: true,
      ),
      home: const HealthCheckPage(),
    );
  }
}

/// M0 end state: proves the phone can reach the backend over the LAN.
/// This screen is replaced by the real app shell in M4 (T4.1).
class HealthCheckPage extends StatefulWidget {
  const HealthCheckPage({super.key});

  @override
  State<HealthCheckPage> createState() => _HealthCheckPageState();
}

class _HealthCheckPageState extends State<HealthCheckPage> {
  String _status = 'Not checked yet';
  bool _loading = false;

  Future<void> _check() async {
    setState(() {
      _loading = true;
      _status = 'Checking...';
    });
    try {
      final response = await http
          .get(Uri.parse(ApiConfig.baseUrl))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        setState(() => _status = 'Backend says: ${body['status']}');
      } else {
        setState(() => _status = 'Backend returned ${response.statusCode}');
      }
    } catch (error) {
      setState(() => _status = 'Could not reach the backend: $error');
    } finally {
      setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Fuelo')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('API base URL', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 4),
              Text(ApiConfig.baseUrl, textAlign: TextAlign.center),
              const SizedBox(height: 32),
              Text(_status, textAlign: TextAlign.center),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _loading ? null : _check,
                child: const Text('Check backend'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
