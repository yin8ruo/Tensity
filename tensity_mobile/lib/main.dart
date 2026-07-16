import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:file_picker/file_picker.dart';
import 'package:ffmpeg_kit_flutter_audio/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_audio/return_code.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter/services.dart';

import 'package:tensity_mobile/src/rust/frb_generated.dart';
import 'package:tensity_mobile/src/rust/api/physics.dart';
import 'package:tensity_mobile/services/update_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Tensity 弦音测磅',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        primaryColor: const Color(0xFF00F2FE),
        scaffoldBackgroundColor: const Color(0xFF0B0D19),
        cardColor: const Color(0xFF14182E),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF00F2FE),
          secondary: Color(0xFF4FACFE),
          surface: Color(0xFF14182E),
        ),
      ),
      home: const MainScreen(),
    );
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _activeTab = 0; // 0: Measure, 1: Report, 2: Spectrum, 3: Rackets

  // State parameters
  String _shapeType = "平头拍 (Isometric)";
  String _activeNode = "center"; // "center", "top", "side"
  String _stringModel = "默认 (0.66mm尼龙线)";
  List<String> _stringModels = ["默认 (0.66mm尼龙线)"];

  // Custom parameters controllers
  final TextEditingController _diameterController = TextEditingController(text: "0.67");
  final TextEditingController _densityController = TextEditingController(text: "1100.0");
  final TextEditingController _lEffController = TextEditingController(text: "0.242");
  final TextEditingController _stringsNController = TextEditingController(text: "22.0");
  
  // Recorded float samples
  List<double>? _centerY;
  List<double>? _topY;
  List<double>? _sideY;

  // Analysis result
  MultiPointResult? _result;
  bool _isRecording = false;
  String _statusMsg = "请选择敲击点并点击下方按钮录音";
  
  final AudioRecorder _recorder = AudioRecorder();
  StreamSubscription<RecordState>? _recordSub;

  // Racket database states
  List<dynamic> _rackets = [];
  String? _viewingRacketId;
  String? _selectedRacketIdToSave;

  Future<File> _getDatabaseFile() async {
    final directory = await getApplicationDocumentsDirectory();
    return File('${directory.path}/rackets_data.json');
  }

  Future<void> _loadRackets() async {
    try {
      final file = await _getDatabaseFile();
      if (await file.exists()) {
        final content = await file.readAsString();
        setState(() {
          _rackets = jsonDecode(content);
          if (_rackets.isNotEmpty) {
            _selectedRacketIdToSave = _rackets.first['id'];
          }
        });
      } else {
        // Initialize with beautiful Demo rackets (Yonex Astrox 100ZZ & Victor Thruster F)
        final now = DateTime.now();
        final demoRackets = [
          {
            "id": "demo_astrox_100zz",
            "name": "尤尼克斯 天斧 100ZZ",
            "model": "Yonex Astrox 100ZZ",
            "stringModel": "BG66 Ultimax",
            "targetTension": 26.0,
            "createTime": now.subtract(const Duration(days: 14)).toIso8601String(),
            "history": [
              {
                "date": now.subtract(const Duration(days: 14)).toIso8601String(),
                "avgTension": 25.8,
                "mainTension": 26.2,
                "crossTension": 25.4,
                "uniformityScore": 96.0,
                "decayRate": 0.0
              },
              {
                "date": now.subtract(const Duration(days: 7)).toIso8601String(),
                "avgTension": 25.1,
                "mainTension": 25.6,
                "crossTension": 24.6,
                "uniformityScore": 92.0,
                "decayRate": 2.7
              },
              {
                "date": now.toIso8601String(),
                "avgTension": 24.5,
                "mainTension": 25.0,
                "crossTension": 24.0,
                "uniformityScore": 89.0,
                "decayRate": 5.0
              }
            ]
          },
          {
            "id": "demo_thruster_f",
            "name": "胜利 隼 (Thruster F)",
            "model": "Victor Thruster F",
            "stringModel": "BG80",
            "targetTension": 27.5,
            "createTime": now.subtract(const Duration(days: 7)).toIso8601String(),
            "history": [
              {
                "date": now.subtract(const Duration(days: 7)).toIso8601String(),
                "avgTension": 27.2,
                "mainTension": 27.8,
                "crossTension": 26.6,
                "uniformityScore": 95.0,
                "decayRate": 0.0
              },
              {
                "date": now.toIso8601String(),
                "avgTension": 26.5,
                "mainTension": 27.1,
                "crossTension": 25.9,
                "uniformityScore": 93.0,
                "decayRate": 2.5
              }
            ]
          }
        ];
        
        setState(() {
          _rackets = demoRackets;
          _selectedRacketIdToSave = "demo_astrox_100zz";
        });
        
        await file.writeAsString(jsonEncode(demoRackets));
      }
    } catch (e) {
      debugPrint("Error loading rackets: $e");
    }
  }

  Future<void> _saveRackets() async {
    try {
      final file = await _getDatabaseFile();
      await file.writeAsString(jsonEncode(_rackets));
    } catch (e) {
      debugPrint("Error saving rackets: $e");
    }
  }

  Future<void> _addRacket(String name, String model, String stringModel, double targetTension) async {
    final newRacket = {
      "id": DateTime.now().millisecondsSinceEpoch.toString(),
      "name": name,
      "model": model,
      "stringModel": stringModel,
      "targetTension": targetTension,
      "createTime": DateTime.now().toIso8601String(),
      "history": []
    };
    
    setState(() {
      _rackets.add(newRacket);
      _selectedRacketIdToSave = newRacket["id"] as String;
    });
    await _saveRackets();
  }

  Future<void> _addRecordToRacket(String racketId, double avg, double main, double cross, double uniformity, double decay) async {
    final nowStr = DateTime.now().toIso8601String();
    
    setState(() {
      for (var racket in _rackets) {
        if (racket["id"] == racketId) {
          racket["history"].add({
            "date": nowStr,
            "avgTension": avg,
            "mainTension": main,
            "crossTension": cross,
            "uniformityScore": uniformity,
            "decayRate": decay
          });
        }
      }
    });
    await _saveRackets();
  }

  Future<void> _exportRacketsData() async {
    try {
      final dataStr = jsonEncode(_rackets);
      final bytes = Uint8List.fromList(utf8.encode(dataStr));
      
      final String? path = await FilePicker.platform.saveFile(
        dialogTitle: '导出拍包备份数据',
        fileName: 'tensity_rackets_backup.json',
        bytes: bytes,
      );
      
      if (path != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("备份导出成功！已保存备份文件。"),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("备份导出失败: $e"),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  Future<void> _importRacketsData() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      
      if (result == null || result.files.single.path == null) return;
      
      final file = File(result.files.single.path!);
      final content = await file.readAsString();
      final parsed = jsonDecode(content);
      
      // Validation schema check
      if (parsed is! List) {
        throw const FormatException("备份数据格式不符合规范 (必须是球拍列表)");
      }
      
      for (var racket in parsed) {
        if (racket is! Map || 
            !racket.containsKey("id") || 
            !racket.containsKey("name") || 
            !racket.containsKey("history")) {
          throw const FormatException("球拍结构不完整，缺少 id, name 或 history 字段");
        }
      }
      
      // Secondary confirmation
      bool? confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF14182E),
          title: const Text("确认导入备份"),
          content: const Text("导入此备份数据将会完全【覆盖】手机当前的球拍记录，此操作不可撤销，是否继续？"),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text("取消", style: TextStyle(color: Colors.white70)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text("覆盖导入", style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
      
      if (confirm == true) {
        setState(() {
          _rackets = parsed;
          if (_rackets.isNotEmpty) {
            _selectedRacketIdToSave = _rackets.first['id'];
          } else {
            _selectedRacketIdToSave = null;
          }
          _viewingRacketId = null;
        });
        
        await _saveRackets();
        
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text("备份导入并覆盖成功！"),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text("备份导入失败: $e"),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    _loadStringModels();
    _loadRackets();
    _recordSub = _recorder.onStateChanged().listen((state) {
      setState(() {
        _isRecording = state == RecordState.record;
      });
    });
    
    // Startup OTA check
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) {
        UpdateService.checkForUpdates(context, silent: true);
      }
    });
  }

  Future<void> _loadStringModels() async {
    try {
      final models = await listStringModels();
      setState(() {
        _stringModels = ["默认 (0.66mm尼龙线)", "手动输入线径", "高级自定义", ...models];
      });
    } catch (e) {
      debugPrint("Failed to load string models: $e");
    }
  }

  String _getFormattedStringModel() {
    if (_stringModel == "手动输入线径") {
      final diameter = double.tryParse(_diameterController.text) ?? 0.67;
      return "CUSTOM:dia=$diameter";
    } else if (_stringModel == "高级自定义") {
      final diameter = double.tryParse(_diameterController.text) ?? 0.67;
      final density = double.tryParse(_densityController.text) ?? 1100.0;
      final lEff = double.tryParse(_lEffController.text) ?? 0.242;
      final stringsN = double.tryParse(_stringsNController.text) ?? 22.0;
      return "CUSTOM:dia=$diameter,den=$density,len=$lEff,num=$stringsN";
    }
    return _stringModel;
  }

  @override
  void dispose() {
    _recordSub?.cancel();
    _recorder.dispose();
    _diameterController.dispose();
    _densityController.dispose();
    _lEffController.dispose();
    _stringsNController.dispose();
    super.dispose();
  }

  // Request recording permission
  Future<bool> _checkPermission() async {
    final status = await Permission.microphone.status;
    if (status.isGranted) return true;
    final result = await Permission.microphone.request();
    return result.isGranted;
  }

  // Start recording
  Future<void> _startRecording() async {
    try {
      if (!await _checkPermission()) {
        setState(() {
          _statusMsg = "Error: 未授予麦克风录音权限";
        });
        return;
      }

      final tempDir = await getTemporaryDirectory();
      final path = '${tempDir.path}/tensity_tap.pcm';
      final file = File(path);
      if (await file.exists()) {
        await file.delete();
      }

      setState(() {
        _statusMsg = "正在录音... 请对准球拍敲击 3-5 次，完成后再次点击下方按钮结束。";
      });

      await _recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 48000,
          numChannels: 1,
        ),
        path: path,
      );
    } catch (e) {
      setState(() {
        _statusMsg = "录音启动失败: $e";
      });
    }
  }

  // Stop recording and process audio data
  Future<void> _stopRecording() async {
    try {
      final path = await _recorder.stop();
      if (path == null) return;
      
      setState(() {
        _statusMsg = "录音结束，正在提取音频特征...";
      });

      // Read PCM 16-bit file
      final file = File(path);
      if (!await file.exists()) {
        setState(() {
          _statusMsg = "Error: 找不到录音暂存文件";
        });
        return;
      }

      // Convert raw recorded PCM to persistent WAV copy
      final tempDir = await getTemporaryDirectory();
      final persistentWavPath = '${tempDir.path}/tensity_${_activeNode}.wav';
      await FFmpegKit.execute('-y -f s16le -ar 48000 -ac 1 -i "$path" -acodec pcm_s16le "$persistentWavPath"');

      final bytes = await file.readAsBytes();
      final int16List = bytes.buffer.asInt16List();
      if (int16List.isEmpty) {
        setState(() {
          _statusMsg = "Error: 录音数据为空，请重新录制";
        });
        return;
      }

      // Convert Int16 PCM to Float32 List
      final float32List = int16List.map((sample) => sample / 32768.0).toList();

      // Update node samples
      if (_activeNode == "center") {
        _centerY = float32List;
        _topY = null;
        _sideY = null;
        _result = null;
      } else if (_activeNode == "top") {
        if (_centerY == null) {
          setState(() {
            _statusMsg = "请先录制【中心点】以获得基准张力！";
          });
          return;
        }
        _topY = float32List;
      } else if (_activeNode == "side") {
        if (_centerY == null) {
          setState(() {
            _statusMsg = "请先录制【中心点】以获得基准张力！";
          });
          return;
        }
        _sideY = float32List;
      }

      // Run FFI calculations
      if (_centerY != null) {
        final Float32List? topFloat32 = _topY != null ? Float32List.fromList(_topY!) : null;
        final Float32List? sideFloat32 = _sideY != null ? Float32List.fromList(_sideY!) : null;

        final res = await analyzeMultiPoint(
          centerY: _centerY!,
          topY: topFloat32,
          sideY: sideFloat32,
          sr: BigInt.from(48000),
          shapeType: _shapeType,
          stringModel: _getFormattedStringModel(),
        );

        setState(() {
          _result = res;
          _statusMsg = "分析成功！已生成物理解析报告";
          
          // Switch to report tab if center node was measured
          if (_activeNode == "center") {
            _activeTab = 1;
          }
        });
      }
    } catch (e) {
      setState(() {
        _statusMsg = "分析失败: $e";
      });
    }
  }

  Future<void> _recalculateTension() async {
    if (_centerY == null) return;
    try {
      final Float32List? topFloat32 = _topY != null ? Float32List.fromList(_topY!) : null;
      final Float32List? sideFloat32 = _sideY != null ? Float32List.fromList(_sideY!) : null;

      final res = await analyzeMultiPoint(
        centerY: _centerY!,
        topY: topFloat32,
        sideY: sideFloat32,
        sr: BigInt.from(48000),
        shapeType: _shapeType,
        stringModel: _getFormattedStringModel(),
      );

      setState(() {
        _result = res;
        _statusMsg = "参数更改，张力已重新计算！";
      });
    } catch (e) {
      setState(() {
        _statusMsg = "重新计算失败: $e";
      });
    }
  }

  Future<void> _exportRawSpectrumData() async {
    if (_result == null) return;
    
    // Prompt user to select directory
    final selectedDir = await FilePicker.platform.getDirectoryPath();
    if (selectedDir == null) return;

    final Map<String, dynamic> reportData = {
      "racket_name": _result!.center.stringModel,
      "shape_type": _result!.center.shapeType,
      "global_tension_lbs": _result!.center.tensionLbs,
      "joint_tension_lbs": _result!.center.jointTensionLbs,
      "center_warning": _result!.centerWarning,
      "top_warning": _result!.topWarning,
      "side_warning": _result!.sideWarning,
      "analysis_results": {
        "center": {
          "f1": _result!.center.f1,
          "tension_lbs": _result!.center.tensionLbs,
          "tension_main": _result!.center.physicsReport.tensionMain,
          "tension_cross": _result!.center.physicsReport.tensionCross,
          "pressure_balance": _result!.center.physicsReport.pressureBalance,
          "shape_diagnosis": _result!.center.physicsReport.shapeDiagnosis,
          "uniformity_score": _result!.center.physicsReport.uniformityScore,
          "q_factor": _result!.center.physicsReport.qFactor,
          "decay_rate": _result!.center.physicsReport.decayRate,
          "elasticity": _result!.center.physicsReport.elasticity,
          "attack_time_ms": _result!.center.physicsReport.attackTimeMs,
          "feel_score": _result!.center.physicsReport.feelScore,
          "feel_diagnosis": _result!.center.physicsReport.feelDiagnosis,
          "power_kjs": _result!.center.physicsReport.powerKjs,
          "rebound_speed_ms": _result!.center.physicsReport.reboundSpeedMs,
          "power_control_balance": _result!.center.physicsReport.powerControlBalance,
          "matched_peaks": _result!.center.matchedPeaks.map((p) => {
            "name": p.name,
            "freq": p.freq,
            "mag": p.mag,
            "ratio": p.ratio,
          }).toList(),
          "freqs": _result!.center.freqs,
          "mags": _result!.center.mags,
        },
      }
    };
    
    if (_result!.top != null) {
      reportData["analysis_results"]["top"] = {
        "f1": _result!.top!.f1,
        "tension_lbs": _result!.top!.tensionLbs,
        "tension_main": _result!.top!.physicsReport.tensionMain,
        "tension_cross": _result!.top!.physicsReport.tensionCross,
        "pressure_balance": _result!.top!.physicsReport.pressureBalance,
        "matched_peaks": _result!.top!.matchedPeaks.map((p) => {
          "name": p.name,
          "freq": p.freq,
          "mag": p.mag,
          "ratio": p.ratio,
        }).toList(),
        "freqs": _result!.top!.freqs,
        "mags": _result!.top!.mags,
      };
    }
    
    if (_result!.side != null) {
      reportData["analysis_results"]["side"] = {
        "f1": _result!.side!.f1,
        "tension_lbs": _result!.side!.tensionLbs,
        "tension_main": _result!.side!.physicsReport.tensionMain,
        "tension_cross": _result!.side!.physicsReport.tensionCross,
        "pressure_balance": _result!.side!.physicsReport.pressureBalance,
        "matched_peaks": _result!.side!.matchedPeaks.map((p) => {
          "name": p.name,
          "freq": p.freq,
          "mag": p.mag,
          "ratio": p.ratio,
        }).toList(),
        "freqs": _result!.side!.freqs,
        "mags": _result!.side!.mags,
      };
    }
    try {
      final tempDir = await getTemporaryDirectory();
      final exportDir = Directory(selectedDir);
      
      // Write JSON file
      final jsonFile = File('${exportDir.path}/tensity_analysis_result.json');
      await jsonFile.writeAsString(const JsonEncoder.withIndent('  ').convert(reportData));
      
      int copiedCount = 0;
      for (final node in ["center", "top", "side"]) {
        final srcFile = File('${tempDir.path}/tensity_$node.wav');
        if (await srcFile.exists()) {
          final destFile = File('${exportDir.path}/tensity_$node.wav');
          await srcFile.copy(destFile.path);
          copiedCount++;
        }
      }
      
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("🧪 诊断数据包导出成功！已保存 $copiedCount 个音频和 1 个报告 JSON"),
            backgroundColor: Colors.teal,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text("Error: 导出失败 $e"),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  Future<void> _copyResultTextToClipboard() async {
    if (_result == null) return;
    
    final data = _result!.center;
    final r = data.physicsReport;
    
    final StringBuffer sb = StringBuffer();
    sb.writeln("--- Tensity 诊断报告 ---");
    sb.writeln("球拍名称: ${data.stringModel} (${data.shapeType})");
    sb.writeln("整体折合张力: ${data.tensionLbs.toStringAsFixed(1)} 磅");
    sb.writeln("联合修正张力: ${data.jointTensionLbs.toStringAsFixed(1)} 磅");
    sb.writeln("横弦张力 (Cross): ${r.tensionCross.toStringAsFixed(1)} 磅");
    sb.writeln("竖弦张力 (Main): ${r.tensionMain.toStringAsFixed(1)} 磅");
    sb.writeln("纵横平衡指数: ${r.pressureBalance.toStringAsFixed(3)}");
    sb.writeln("形变诊断: ${r.shapeDiagnosis}");
    sb.writeln("线床均匀度: ${r.uniformityScore.toStringAsFixed(0)} 分 (Q值: ${r.qFactor.toStringAsFixed(1)})");
    sb.writeln("弹性衰减率: ${r.decayRate.toStringAsFixed(1)} (${r.elasticity})");
    sb.writeln("击球势能: ${r.powerKjs.toStringAsFixed(1)} kJ/s (出球初速: ${r.reboundSpeedMs.toStringAsFixed(1)} m/s)");
    sb.writeln("手感评分: ${r.feelScore.toStringAsFixed(0)} 分 (驻留时间: ${r.attackTimeMs.toStringAsFixed(2)} ms, 诊断: ${r.feelDiagnosis})");
    sb.writeln("平衡分析: ${r.powerControlBalance}");
    
    if (_result!.centerWarning.isNotEmpty) sb.writeln("中心警告: ${_result!.centerWarning}");
    if (_result!.topWarning.isNotEmpty) sb.writeln("拍头警告: ${_result!.topWarning}");
    if (_result!.sideWarning.isNotEmpty) sb.writeln("拍侧警告: ${_result!.sideWarning}");
    
    sb.writeln("\n--- 共振特征峰 ---");
    for (final p in data.matchedPeaks) {
      sb.writeln("${p.name}: ${p.freq.toStringAsFixed(1)} Hz (幅度: ${p.mag.toStringAsFixed(4)})");
    }
    
    await Clipboard.setData(ClipboardData(text: sb.toString()));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("📋 诊断报告文本已成功复制到剪贴板！"),
          backgroundColor: Colors.teal,
        ),
      );
    }
  }

  // Clear all measurements
  Future<void> _reset() async {
    final tempDir = await getTemporaryDirectory();
    for (final node in ["center", "top", "side"]) {
      final f = File('${tempDir.path}/tensity_$node.wav');
      if (await f.exists()) {
        try {
          await f.delete();
        } catch (_) {}
      }
    }
    setState(() {
      _centerY = null;
      _topY = null;
      _sideY = null;
      _result = null;
      _activeNode = "center";
      _statusMsg = "请选择敲击点并点击下方按钮录音";
    });
  }

  // Import audio file
  Future<void> _importFile() async {
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['wav', 'pcm', 'm4a', 'mp3', 'aac', 'ogg', 'flac'],
      );

      if (result != null && result.files.single.path != null) {
        setState(() {
          _statusMsg = "正在处理音频文件...";
        });

        final inputPath = result.files.single.path!;
        final tempDir = await getTemporaryDirectory();
        final outputPath = '${tempDir.path}/temp_converted_${DateTime.now().millisecondsSinceEpoch}.wav';

        // Convert any audio to WAV (16-bit PCM, 48kHz, mono)
        final session = await FFmpegKit.execute('-y -i "$inputPath" -acodec pcm_s16le -ar 48000 -ac 1 "$outputPath"');
        final returnCode = await session.getReturnCode();

        if (!ReturnCode.isSuccess(returnCode)) {
          final logs = await session.getLogsAsString();
          debugPrint("FFmpeg Error: $logs");
          setState(() {
            _statusMsg = "Error: 音频解码失败";
          });
          return;
        }

        setState(() {
          _statusMsg = "读取波形中...";
        });

        final file = File(outputPath);
        final bytes = await file.readAsBytes();
        
        List<double> float32List;
        
        // Find "data" chunk
        int dataOffset = 12; // Skip RIFF header
        bool foundData = false;
        while (dataOffset < bytes.length - 8) {
          final chunkId = String.fromCharCodes(bytes.sublist(dataOffset, dataOffset + 4));
          final chunkSize = bytes[dataOffset + 4] | (bytes[dataOffset + 5] << 8) | (bytes[dataOffset + 6] << 16) | (bytes[dataOffset + 7] << 24);
          if (chunkId == 'data') {
            dataOffset += 8;
            foundData = true;
            break;
          }
          dataOffset += 8 + chunkSize;
        }
        
        if (!foundData) {
          setState(() {
            _statusMsg = "Error: 无法提取无损波形流";
          });
          return;
        }
        
        final pcmBytes = bytes.sublist(dataOffset);
        final int16List = pcmBytes.buffer.asInt16List(pcmBytes.offsetInBytes, pcmBytes.lengthInBytes ~/ 2);
        float32List = int16List.map((sample) => sample / 32768.0).toList();

        // Copy to persistent path before cleaning up temp converted file
        final persistentWavPath = '${tempDir.path}/tensity_${_activeNode}.wav';
        try {
          if (await file.exists()) {
            await file.copy(persistentWavPath);
            await file.delete();
          }
        } catch (_) {}

        if (float32List.isEmpty) {
          setState(() {
            _statusMsg = "Error: 音频数据为空";
          });
          return;
        }

        // Update node samples
        if (_activeNode == "center") {
          _centerY = float32List;
          _topY = null;
          _sideY = null;
          _result = null;
        } else if (_activeNode == "top") {
          if (_centerY == null) {
            setState(() {
              _statusMsg = "请先提供【中心点】录音以获得基准张力！";
            });
            return;
          }
          _topY = float32List;
        } else if (_activeNode == "side") {
          if (_centerY == null) {
            setState(() {
              _statusMsg = "请先提供【中心点】录音以获得基准张力！";
            });
            return;
          }
          _sideY = float32List;
        }

        setState(() {
          _statusMsg = "文件读取成功，正在分析...";
        });

        // Run FFI calculations
        if (_centerY != null) {
          final Float32List? topFloat32 = _topY != null ? Float32List.fromList(_topY!) : null;
          final Float32List? sideFloat32 = _sideY != null ? Float32List.fromList(_sideY!) : null;

          final res = await analyzeMultiPoint(
            centerY: _centerY!,
            topY: topFloat32,
            sideY: sideFloat32,
            sr: BigInt.from(48000), // Note: Hardcoded assumption that imported file is 48kHz
            shapeType: _shapeType,
            stringModel: _getFormattedStringModel(),
          );

          setState(() {
            _result = res;
            _statusMsg = "分析成功！已生成物理解析报告";
            
            // Switch to report tab if center node was measured
            if (_activeNode == "center") {
              _activeTab = 1;
            }
          });
        }
      }
    } catch (e) {
      setState(() {
        _statusMsg = "导入失败: $e";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF0F1123), Color(0xFF06070D)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: Text(
            _activeTab == 3 ? '我的拍包' : 'TENSITY PRO',
            style: const TextStyle(
              fontWeight: FontWeight.w900,
              letterSpacing: 2,
              color: Colors.white,
            ),
          ),
          actions: _activeTab == 3
              ? [
                  IconButton(
                    icon: const Icon(Icons.file_upload_rounded, color: Colors.white70),
                    tooltip: '导入备份',
                    onPressed: _importRacketsData,
                  ),
                  IconButton(
                    icon: const Icon(Icons.file_download_rounded, color: Colors.white70),
                    tooltip: '导出备份',
                    onPressed: _exportRacketsData,
                  ),
                ]
              : [
                  if (_activeTab == 0) ...[
                    IconButton(
                      icon: const Icon(Icons.feedback_rounded, color: Colors.white70),
                      tooltip: '反馈校准数据',
                      onPressed: _showCalibrationFeedbackDialog,
                    ),
                    IconButton(
                      icon: const Icon(Icons.system_update_rounded, color: Colors.white70),
                      tooltip: '检查更新',
                      onPressed: () => UpdateService.checkForUpdates(context, silent: false),
                    ),
                  ],
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded, color: Colors.white70),
                    onPressed: _reset,
                  ),
                ],
        ),
        body: _buildBody(),
        bottomNavigationBar: BottomNavigationBar(
          type: BottomNavigationBarType.fixed,
          backgroundColor: const Color(0xFF14182E).withOpacity(0.8),
          selectedItemColor: const Color(0xFF00F2FE),
          unselectedItemColor: Colors.white30,
          currentIndex: _activeTab,
          onTap: (index) {
            setState(() {
              _activeTab = index;
            });
          },
          items: const [
            BottomNavigationBarItem(
              icon: Icon(Icons.radio_button_checked_rounded),
              label: '测磅',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.analytics_rounded),
              label: '物理解析',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.area_chart_rounded),
              label: '频谱分析',
            ),
            BottomNavigationBarItem(
              icon: Icon(Icons.inventory_2_rounded),
              label: '我的拍包',
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    switch (_activeTab) {
      case 0:
        return _buildMeasureTab();
      case 1:
        return _buildReportTab();
      case 2:
        return _buildSpectrumTab();
      case 3:
        return _buildRacketsTab();
      default:
        return Container();
    }
  }

  // --- TAB 1: MEASURE TAB ---
  Widget _buildMeasureTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20.0),
      child: Column(
        children: [
          // Shape Selection Card
          _buildGlassCard(
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      "球拍框形:",
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    DropdownButton<String>(
                      value: _shapeType,
                      dropdownColor: const Color(0xFF14182E),
                      underline: Container(),
                      items: ["平头拍 (Isometric)", "圆头拍 (Oval)"].map((type) {
                        return DropdownMenuItem(
                          value: type,
                          child: Text(type),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            _shapeType = val;
                          });
                          _recalculateTension();
                        }
                      },
                    ),
                  ],
                ),
                const Divider(color: Colors.white12, height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      "使用线材:",
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    DropdownButton<String>(
                      value: _stringModel,
                      dropdownColor: const Color(0xFF14182E),
                      underline: Container(),
                      items: _stringModels.map((model) {
                        return DropdownMenuItem(
                          value: model,
                          child: Text(model, style: TextStyle(
                            color: model == "默认 (0.66mm尼龙线)" ? Colors.white54 : Colors.white
                          )),
                        );
                      }).toList(),
                      onChanged: (val) {
                        if (val != null) {
                          setState(() {
                            _stringModel = val;
                          });
                          _recalculateTension();
                        }
                      },
                    ),
                  ],
                ),
                if (_stringModel == "手动输入线径") ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Text("自定义线径 (mm):", style: TextStyle(color: Colors.white70)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: SizedBox(
                          height: 36,
                          child: TextField(
                            controller: _diameterController,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            style: const TextStyle(color: Colors.white, fontSize: 14),
                            onChanged: (_) => _recalculateTension(),
                            decoration: InputDecoration(
                              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                              filled: true,
                              fillColor: Colors.white10,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(6),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (_stringModel == "高级自定义") ...[
                  const SizedBox(height: 12),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 2.8,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text("线径 (mm):", style: TextStyle(color: Colors.white70, fontSize: 12)),
                          const SizedBox(height: 4),
                          Expanded(
                            child: TextField(
                              controller: _diameterController,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              style: const TextStyle(color: Colors.white, fontSize: 13),
                              onChanged: (_) => _recalculateTension(),
                              decoration: InputDecoration(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                filled: true,
                                fillColor: Colors.white10,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(6),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text("密度 (kg/m³):", style: TextStyle(color: Colors.white70, fontSize: 12)),
                          const SizedBox(height: 4),
                          Expanded(
                            child: TextField(
                              controller: _densityController,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              style: const TextStyle(color: Colors.white, fontSize: 13),
                              onChanged: (_) => _recalculateTension(),
                              decoration: InputDecoration(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                filled: true,
                                fillColor: Colors.white10,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(6),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text("有效弦长 (m):", style: TextStyle(color: Colors.white70, fontSize: 12)),
                          const SizedBox(height: 4),
                          Expanded(
                            child: TextField(
                              controller: _lEffController,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              style: const TextStyle(color: Colors.white, fontSize: 13),
                              onChanged: (_) => _recalculateTension(),
                              decoration: InputDecoration(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                filled: true,
                                fillColor: Colors.white10,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(6),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text("穿线数 N:", style: TextStyle(color: Colors.white70, fontSize: 12)),
                          const SizedBox(height: 4),
                          Expanded(
                            child: TextField(
                              controller: _stringsNController,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              style: const TextStyle(color: Colors.white, fontSize: 13),
                              onChanged: (_) => _recalculateTension(),
                              decoration: InputDecoration(
                                contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                filled: true,
                                fillColor: Colors.white10,
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(6),
                                  borderSide: BorderSide.none,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Interactive Racket Diagram
          _buildRacketDiagram(),
          const SizedBox(height: 16),

          // Action Status Text
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.04),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _statusMsg,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: _statusMsg.contains("Error") || _statusMsg.contains("失败")
                    ? Colors.redAccent
                    : Colors.white.withOpacity(0.8),
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Huge Record Button
          _buildRecordButton(),
        ],
      ),
    );
  }

  Widget _buildRacketDiagram() {
    final isCenterMeasured = _centerY != null;
    final isTopMeasured = _topY != null;
    final isSideMeasured = _sideY != null;

    return Column(
      children: [
        Center(
          child: Container(
            height: 220,
            width: 170,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white12, width: 2),
              borderRadius: BorderRadius.all(
                _shapeType.contains("平头") ? const Radius.elliptical(85, 70) : const Radius.elliptical(85, 110),
              ),
              color: Colors.white.withOpacity(0.01),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF00F2FE).withOpacity(0.02),
                  blurRadius: 20,
                  spreadRadius: 2,
                )
              ]
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: Opacity(
                    opacity: 0.05,
                    child: GridPaper(
                      color: Colors.white,
                      interval: 20,
                      subdivisions: 1,
                    ),
                  ),
                ),
                // Top Node
                Positioned(
                  top: 15,
                  child: _buildInteractiveDot("top", isTopMeasured),
                ),
                // Center Node
                Positioned(
                  child: _buildInteractiveDot("center", isCenterMeasured),
                ),
                // Side Node
                Positioned(
                  right: 15,
                  child: _buildInteractiveDot("side", isSideMeasured),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _buildNodeInfoCard("top", "拍头 (12点)", isTopMeasured, _result?.tensionTopLbs, _result?.topHealth),
            _buildNodeInfoCard("center", "中心点 (甜区)", isCenterMeasured, _result?.center.tensionLbs, null),
            _buildNodeInfoCard("side", "拍侧 (对角线)", isSideMeasured, _result?.tensionSideLbs, _result?.sideHealth),
          ],
        ),
      ],
    );
  }

  Widget _buildInteractiveDot(String id, bool isMeasured) {
    final isActive = _activeNode == id;
    Color dotColor = Colors.white24;
    IconData icon = Icons.circle;
    
    if (isActive) {
      dotColor = const Color(0xFF00F2FE);
      icon = id == "center" ? Icons.center_focus_strong : (id == "top" ? Icons.arrow_upward : Icons.arrow_forward);
    } else if (isMeasured) {
      dotColor = Colors.greenAccent;
      icon = Icons.check_circle;
    } else {
      icon = id == "center" ? Icons.center_focus_strong : (id == "top" ? Icons.arrow_upward : Icons.arrow_forward);
    }

    return GestureDetector(
      onTap: () {
        setState(() {
          _activeNode = id;
        });
      },
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: const Color(0xFF14182E),
          shape: BoxShape.circle,
          border: Border.all(color: dotColor, width: 2),
          boxShadow: [
            if (isActive)
              BoxShadow(
                color: const Color(0xFF00F2FE).withOpacity(0.4),
                blurRadius: 8,
                spreadRadius: 2,
              ),
          ],
        ),
        child: Center(
          child: Icon(
             icon,
             size: 14,
             color: dotColor,
          ),
        ),
      ),
    );
  }

  Widget _buildNodeInfoCard(String id, String label, bool isMeasured, double? measuredVal, double? health) {
    final isActive = _activeNode == id;
    Color borderC = isActive ? const Color(0xFF00F2FE) : Colors.white12;
    
    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            _activeNode = id;
          });
        },
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.02),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderC, width: 1.5),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 10,
                  color: isActive ? const Color(0xFF00F2FE) : Colors.white54,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              if (isMeasured && measuredVal != null) ...[
                Text(
                  "${measuredVal.toStringAsFixed(1)} 磅",
                  style: const TextStyle(
                    fontSize: 13,
                    color: Colors.white,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                if (health != null)
                  Text(
                    "健康: ${health.toStringAsFixed(0)}%",
                    style: TextStyle(
                      fontSize: 8,
                      color: health > 85 ? Colors.greenAccent : Colors.orangeAccent,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
              ] else
                const Text(
                  "未录制",
                  style: TextStyle(
                    fontSize: 11,
                    color: Colors.white24,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRecordButton() {
    return Center(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          GestureDetector(
            onTap: () {
              if (_isRecording) {
                _stopRecording();
              } else {
                _startRecording();
              }
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              height: 100,
              width: 100,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: _isRecording
                    ? const LinearGradient(colors: [Colors.redAccent, Color(0xFFE94560)])
                    : const LinearGradient(colors: [Color(0xFF00F2FE), Color(0xFF4FACFE)]),
                boxShadow: [
                  BoxShadow(
                    color: _isRecording
                        ? Colors.redAccent.withOpacity(0.5)
                        : const Color(0xFF00F2FE).withOpacity(0.4),
                    blurRadius: _isRecording ? 30 : 20,
                    spreadRadius: _isRecording ? 8 : 2,
                  )
                ],
              ),
              child: Icon(
                _isRecording ? Icons.mic_rounded : Icons.mic_none_rounded,
                size: 40,
                color: Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 30),
          GestureDetector(
            onTap: _isRecording ? null : _importFile,
            child: Container(
              height: 60,
              width: 60,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: _isRecording ? Colors.white10 : Colors.white.withOpacity(0.1),
                border: Border.all(color: Colors.white24),
              ),
              child: Icon(
                Icons.audio_file_rounded,
                size: 28,
                color: _isRecording ? Colors.white30 : Colors.white70,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --- TAB 2: REPORT TAB ---
  Widget _buildReportTab() {
    if (_result == null) {
      return const Center(
        child: Text(
          "请先在【测磅】页面录音分析中心点数据！",
          style: TextStyle(color: Colors.white30, fontSize: 16),
        ),
      );
    }

    final data = _result!.center;
    final r = data.physicsReport;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Global Tension Giant Banner
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF1F2648), Color(0xFF14182E)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white.withOpacity(0.08)),
            ),
            child: Column(
              children: [
                const Text(
                  "拍面整体刚性折合张力",
                  style: TextStyle(color: Colors.white60, fontSize: 14),
                ),
                const SizedBox(height: 8),
                Text(
                  "${data.tensionLbs.toStringAsFixed(1)} 磅",
                  style: const TextStyle(
                    fontSize: 48,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF00F2FE),
                    letterSpacing: -1,
                  ),
                ),
                Text(
                  "联合模式修正估算: ${data.jointTensionLbs.toStringAsFixed(1)} 磅",
                  style: const TextStyle(color: Colors.white30, fontSize: 12),
                ),
                if (r.resonanceWarning.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    r.resonanceWarning,
                    style: const TextStyle(color: Colors.amberAccent, fontSize: 11),
                    textAlign: TextAlign.center,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Sub-elements Grid
          Row(
            children: [
              Expanded(
                child: _buildValueCard(
                  title: "横弦张力 (Cross)",
                  value: "${r.tensionCross.toStringAsFixed(1)} 磅",
                  color: const Color(0xFF4FACFE),
                  onTap: () => _showPhysicalDetailDialog("tension_cross"),
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: _buildValueCard(
                  title: "竖弦张力 (Main)",
                  value: "${r.tensionMain.toStringAsFixed(1)} 磅",
                  color: const Color(0xFF00F2FE),
                  onTap: () => _showPhysicalDetailDialog("tension_main"),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),

          _buildValueCard(
            title: "纵横压强平衡指数 (Pressure Balance)",
            value: "${r.pressureBalance.toStringAsFixed(3)}",
            subtext: "形变诊断: ${r.shapeDiagnosis}",
            color: Colors.tealAccent,
            onTap: () => _showPhysicalDetailDialog("pressure_balance"),
          ),
          const SizedBox(height: 15),

          Row(
            children: [
              Expanded(
                child: _buildValueCard(
                  title: "线床均匀度 (Uniformity)",
                  value: "${r.uniformityScore.toStringAsFixed(0)}分",
                  subtext: "Q值: ${r.qFactor.toStringAsFixed(1)}",
                  color: Colors.purpleAccent,
                  onTap: () => _showPhysicalDetailDialog("uniformity"),
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: _buildValueCard(
                  title: "线床弹性衰减 (Decay)",
                  value: "${r.decayRate.toStringAsFixed(1)}",
                  subtext: r.elasticity,
                  color: Colors.orangeAccent,
                  onTap: () => _showPhysicalDetailDialog("decay"),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),

          Row(
            children: [
              Expanded(
                child: _buildValueCard(
                  title: "击球势能估算 (Power)",
                  value: "${r.powerKjs.toStringAsFixed(1)} kJ/s",
                  subtext: "出球初速: ${r.reboundSpeedMs.toStringAsFixed(1)} m/s",
                  color: const Color(0xFFE94560),
                  onTap: () => _showPhysicalDetailDialog("power"),
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: _buildValueCard(
                  title: "击球手感评分 (Feel)",
                  value: "${r.feelScore.toStringAsFixed(0)}分",
                  subtext: "驻留: ${r.attackTimeMs.toStringAsFixed(2)}ms\n${r.feelDiagnosis}",
                  color: Colors.pinkAccent,
                  onTap: () => _showPhysicalDetailDialog("feel"),
                ),
              ),
            ],
          ),
          const SizedBox(height: 15),

          _buildValueCard(
            title: "控制与进攻力量倾向分析 (Balance)",
            value: r.powerControlBalance,
            color: Colors.cyanAccent,
            onTap: () => _showPhysicalDetailDialog("balance"),
          ),
          const SizedBox(height: 25),

          // Save to Racket File section
          _buildGlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.bookmark_added_rounded, color: Color(0xFF00F2FE)),
                    SizedBox(width: 8),
                    Text(
                      "将数据归档至我的拍包",
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_rackets.isEmpty) ...[
                  const Text("暂无球拍档案，请前往【我的拍包】板块新建您的球拍。", style: TextStyle(color: Colors.white30, fontSize: 13)),
                ] else ...[
                  Row(
                    children: [
                      const Text("选择球拍: ", style: TextStyle(fontSize: 13, color: Colors.white70)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButton<String>(
                          value: _selectedRacketIdToSave,
                          dropdownColor: const Color(0xFF14182E),
                          isExpanded: true,
                          underline: Container(height: 1, color: Colors.white12),
                          items: _rackets.map<DropdownMenuItem<String>>((racket) {
                            return DropdownMenuItem<String>(
                              value: racket["id"] as String,
                              child: Text(
                                "${racket['name']} (${racket['stringModel']})",
                                style: const TextStyle(fontSize: 13, overflow: TextOverflow.ellipsis),
                              ),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setState(() {
                                _selectedRacketIdToSave = val;
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    height: 44,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF00F2FE),
                        foregroundColor: const Color(0xFF0B0D19),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        elevation: 4,
                      ),
                      onPressed: () async {
                        if (_selectedRacketIdToSave != null) {
                          await _addRecordToRacket(
                            _selectedRacketIdToSave!,
                            data.tensionLbs,
                            r.tensionMain,
                            r.tensionCross,
                            r.uniformityScore,
                            r.decayRate,
                          );
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text("实测张力数据已成功保存至该球拍历史记录中！"),
                              backgroundColor: Colors.green,
                            ),
                          );
                          setState(() {
                            _activeTab = 3; // Switch to rackets tab to show visualization!
                            _viewingRacketId = _selectedRacketIdToSave; // Auto-view the saved racket
                          });
                        }
                      },
                      child: const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.save_rounded, size: 18),
                          SizedBox(width: 8),
                          Text("保存记录并查看衰减曲线", style: TextStyle(fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 15),

          // Developer diagnosis export card
          _buildGlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.terminal_rounded, color: Colors.tealAccent),
                    SizedBox(width: 8),
                    Text(
                      "诊断数据导出 (Diagnosis Export)",
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                  "导出完整诊断数据包（包含实测音频WAV文件与计算报告JSON）到指定文件夹；或者一键将排版好的诊断报告文本复制到剪贴板，方便在聊天窗口快速粘贴发送。",
                  style: TextStyle(color: Colors.white30, fontSize: 12),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: ElevatedButton.icon(
                          icon: const Icon(Icons.drive_folder_upload_rounded, size: 18),
                          label: const Text("导出完整数据包", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.teal.shade800,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onPressed: _exportRawSpectrumData,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SizedBox(
                        height: 44,
                        child: ElevatedButton.icon(
                          icon: const Icon(Icons.copy_all_rounded, size: 18),
                          label: const Text("复制报告文本", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.blueGrey.shade800,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          onPressed: _copyResultTextToClipboard,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }

  Widget _buildValueCard({
    required String title,
    required String value,
    String? subtext,
    required Color color,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: _buildGlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(color: Colors.white.withOpacity(0.55), fontSize: 11),
                  ),
                ),
                if (onTap != null)
                  Icon(
                    Icons.info_outline_rounded,
                    size: 13,
                    color: Colors.white.withOpacity(0.35),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: color,
              ),
            ),
            if (subtext != null) ...[
              const SizedBox(height: 6),
              Text(
                subtext,
                style: const TextStyle(color: Colors.white30, fontSize: 11),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _showPhysicalDetailDialog(String type) {
    String title = "";
    String value = "";
    String formula = "";
    String paperContext = "";
    String advice = "";
    Color accentColor = Colors.white;

    final data = _result?.center;
    if (data == null) return;
    final r = data.physicsReport;

    switch (type) {
      case "tension_cross":
        title = "横弦物理张力 (Cross Tension)";
        value = "${r.tensionCross.toStringAsFixed(1)} 磅";
        accentColor = const Color(0xFF4FACFE);
        formula = "横向张力解算公式 ( Mathieu 边界修正 )：\nLATEX:T_{\\text{cross}} = T_{\\text{total}} \\times \\left(\\frac{W_{\\text{eff}}}{L_{\\text{eff}}}\\right) \\times \\left(\\frac{f_2}{f_1}\\right)";
        paperContext = "基于 2001年《Measurements of string tension in a tennis racket》研究，横竖线因为摩擦锁定(Weaving Friction)和拍框几何长宽比，张力分配极度不对称。本算法结合拍侧敲击音频(S2(1,1)非对称简正模态)进行精确联立求解。";
        advice = "横线的实际测出磅数。由于羽毛球拍是纵向较长的椭圆形状，横线极易跑磅。若测出横线比竖线低 3 磅以上，击球时竖线极易滑动走位并加剧摩擦磨损，下一次穿线时建议增加横线预拉磅数。";
        break;
      case "tension_main":
        title = "竖弦物理张力 (Main Tension)";
        value = "${r.tensionMain.toStringAsFixed(1)} 磅";
        accentColor = const Color(0xFF00F2FE);
        formula = "纵向张力解算公式 ( Mathieu 边界修正 )：\nLATEX:T_{\\text{main}} = T_{\\text{total}} \\times \\left(\\frac{H_{\\text{eff}}}{L_{\\text{eff}}}\\right) \\times \\left(\\frac{f_1}{f_2}\\right)";
        paperContext = "源于 R. Cross 经典椭圆膜简正模态理论。竖线(Main Strings)决定球拍整体的基础基频，承载主要的纵向打击拉伸应力。";
        advice = "竖线实际测出磅数。竖线是球拍控球的温床，也是大部分撞击弹性势能的来源。如果竖线张力明显高于横线，拍框受力容易缩窄变长，影响打击手感。";
        break;
      case "pressure_balance":
        title = "纵横压强平衡指数 (Pressure Balance)";
        value = "${r.pressureBalance.toStringAsFixed(3)}";
        accentColor = Colors.tealAccent;
        formula = "纵横压强平衡指数 (横竖张力之比)：\nLATEX:PB = \\frac{T_{\\text{cross}}}{T_{\\text{main}}}\n形变诊断频偏分裂解算方程：\nLATEX:\\left(\\frac{f_2}{f_1}\\right)^2 = A_{\\text{coeff}} + B_{\\text{coeff}} \\times \\left(\\frac{T_{\\text{cross}}}{T_{\\text{main}}}\\right)\n诊断结论：${r.shapeDiagnosis}";
        paperContext = "源于框架力学边界刚度与二维简正模态特征值分裂理论。横线与竖线拉力的不对称性直接决定了拍框受力的平衡性。";
        advice = "理想平衡指数区间为 0.900 - 1.050。\n"
            "• 若平衡值过低（<0.85），表明横线相对竖线磅数严重亏空，拍框可能会“缩头”（长轴拉长），极易损折拍头；\n"
            "• 若平衡值过高（>1.10），表明横线相对竖线拉力过载，拍框可能会“胀肚”（扁平宽化）。建议穿线时规范横竖拉力配比（标准通常是等磅或横线高2磅内）。";
        break;
      case "uniformity":
        title = "线床均匀度与阻尼分析 (Uniformity)";
        value = "${r.uniformityScore.toStringAsFixed(0)}分";
        accentColor = Colors.purpleAccent;
        formula = "线床谐振品质因数：\nLATEX:Q = \\frac{\\pi \\times f_1}{\\alpha}\n对数衰减率计算式：\nLATEX:\\alpha = \\frac{\\ln\\left(\\frac{A_n}{A_{n+1}}\\right)}{\\Delta t}";
        paperContext = "《Measurements of string tension in a tennis racket》第5节振动衰减分析表明，张力越均匀的线床其阻尼越小，振动的各谐振峰集中度越高，声学品质因数 Q 值（Quality Factor）越大。";
        advice = "得分在 75 分以上属于正常高均匀度。若得分低于 60 分，表明弦面各节点上的张力偏差较大（局部松紧不一）。这通常是因为敲击摩擦或击球导致的“走线”，建议手动理线或定期更换受损线衣。";
        break;
      case "decay":
        title = "线床弹性衰减与物理寿命 (Decay)";
        value = "${r.decayRate.toStringAsFixed(1)}";
        accentColor = Colors.orangeAccent;
        formula = "弹性状态评估：${r.elasticity}\n振动振幅包络衰减函数：\nLATEX:A(t) = A_0 \\times e^{-\\text{Decay} \\times t}\n物理衰减系数：\nLATEX:\\text{Decay} = \\alpha";
        paperContext = "在《Understanding the Dynamic Behaviour of a Tennis Racket》中，线材拉伸越过屈服极限后，材料高分子分子链发生断裂重排，高分子弹性模量丧失，导致自阻尼系数（Decay Rate）显著增加。";
        advice = "正常衰减值在 15.0 - 25.0。衰减值大于 35.0 时，说明线材拉伸已越过弹性形变区，线床发死死寂、失去回弹爆发性能，并极易将击球硬性震动传导至选手手腕，建议立刻剪线重穿。";
        break;
      case "power":
        title = "击球弹性势能释放率 (Power)";
        value = "${r.powerKjs.toStringAsFixed(1)} kJ/s";
        accentColor = const Color(0xFFE94560);
        formula = "等效弦面弹性势能：\nLATEX:E_p = \\frac{1}{2} \\times K_{\\text{stringbed}} \\times x_{\\text{max}}^2\nYeoh 超弹性本构应变能模型：\nLATEX:W(\\overline{\\mathbf{C}}) = C_{10}(\\overline{I}_1 - 3) + \\frac{C_{20}}{2}(\\overline{I}_1 - 3)^2 + \\frac{C_{30}}{3}(\\overline{I}_1 - 3)^3\n非线性刚度校准系数 (筑波大学)：\nLATEX:\\alpha = 0.65";
        paperContext = "依据筑波大学 2020年《A Study on the Mechanical Characteristics of String Planes of Badminton Racquets by Nonlinear Finite Element Analysis》研究，羽毛球线（0.7mm 聚合物尼龙线）在拉伸与强力撞击下表现出强烈的超弹性非线性，采用 Yeoh 本构进行非线性力学表征（C10=145, C20=5990, C30=25300 MPa），揭示了强发力击球时动刚度自适应硬化效应，直接提升了势能释放爆发力。";
        advice = "该指标体现了当前张力下快速抽挡与扣杀的弹性释放效率。由于 Yeoh 非线性刚性硬化效应，在大发力扣杀时，线床会变得比静态更为硬弹，使得爆发力更强，但也使甜区范围相对缩小，要求击球点更为精准。";
        break;
      case "feel":
        title = "击球手感与触球阻尼 (Feel & Dwell)";
        value = "${r.feelScore.toStringAsFixed(0)}分";
        accentColor = Colors.pinkAccent;
        formula = "碰撞等效驻留时间 (当前估计: ${r.attackTimeMs.toStringAsFixed(2)} ms)：\nLATEX:\\tau \\approx \\pi \\times \\sqrt{\\frac{M_{\\text{ball}}}{K_{\\text{stringbed}}}}\n手感诊断：${r.feelDiagnosis}\n等效手感映射关系：\nLATEX:\\tau_{\\text{dwell}} \\propto \\Delta t_{\\text{attack}}";
        paperContext = "羽毛球碰撞球拍时，选手所能感知的瞬态冲量冲击力由触弦的时间决定。本算法基于敲击音频的起振包络 attack 瞬变时间来逼近 Dwell Time。";
        advice = "• 清脆/硬手感（>75分，驻留时间短）：出球极快利落，动力传导直接，极其适合点杀与平抽；\n"
            "• 扎实/软手感（<60分，驻留时间长）：包裹性好，控球 and 拉吊舒适，但出球速度较慢。";
        break;
      case "balance":
        title = "控制与进攻力量倾向分析 (Balance)";
        value = r.powerControlBalance;
        accentColor = Colors.cyanAccent;
        formula = "弦面恢复系数 (CoR)：\nLATEX:e = \\frac{v_{\\text{rebound}}}{v_{\\text{impact}}} = f(T_{\\text{total}}, \\mu_{\\text{string}})\n离轴非线性受力力学方程：\nLATEX:f_3^{(k)} = \\alpha \\times \\frac{\\overline{T}(\\overline{u})}{\\overline{L}^{(k,l)}} \\times (u_3^{(k)} - u_3^{(l)})";
        paperContext = "结合 Mizuno 及筑波大学论文的非线性有限元法，通过对主/交叉线节点的离轴受力 \$f_3^{(k)}\$ 进行空间离散建模，在 \$\\alpha = 0.65\$ 的刚度修正下估算整个线床从边缘向中心递减的刚度场分布，从而科学评估该球拍在进攻与控制上的整体倾向。";
        advice = "• 当显示为偏向【控制】时，意味着线床磅数紧致，出球方向偏角极小，球路极其精准；\n"
            "• 当显示偏向【力量/进攻】时，线床的弹簧储能效应最大，能有效放大选手击球的力量。";
        break;
    }

    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFF14182E),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: accentColor.withOpacity(0.2)),
            boxShadow: [
              BoxShadow(
                color: accentColor.withOpacity(0.1),
                blurRadius: 20,
                spreadRadius: 2,
              )
            ],
          ),
          padding: const EdgeInsets.all(24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: accentColor,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.white54, size: 20),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const Divider(color: Colors.white12, height: 20),
                const Text(
                  "当前测算值 / 状态",
                  style: TextStyle(color: Colors.white30, fontSize: 11),
                ),
                const SizedBox(height: 6),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.w900,
                    color: accentColor,
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  "📐 物理公式与数学推导",
                  style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: formula.split('\n').map((line) {
                    final trimmed = line.trim();
                    if (trimmed.isEmpty) return const SizedBox(height: 6);
                    final isEquation = trimmed.startsWith('LATEX:');
                    if (isEquation) {
                      final tex = trimmed.substring(6);
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6.0),
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.025),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white.withOpacity(0.05)),
                          ),
                          child: Math.tex(
                            tex,
                            mathStyle: MathStyle.display,
                            textStyle: const TextStyle(
                              color: Colors.cyanAccent,
                              fontSize: 14.5,
                            ),
                          ),
                        ),
                      );
                    } else {
                      return Padding(
                        padding: const EdgeInsets.only(top: 10.0, bottom: 4.0),
                        child: Text(
                          trimmed,
                          style: TextStyle(
                            color: accentColor.withOpacity(0.9),
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      );
                    }
                  }).toList(),
                ),
                const SizedBox(height: 20),
                const Text(
                  "📖 论文科学原理支撑",
                  style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  paperContext,
                  style: const TextStyle(color: Colors.white54, fontSize: 11, height: 1.5),
                ),
                const SizedBox(height: 20),
                const Text(
                  "🛠 线床健康诊断与保养建议",
                  style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  advice,
                  style: const TextStyle(color: Colors.white70, fontSize: 11, height: 1.5),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accentColor.withOpacity(0.15),
                      foregroundColor: accentColor,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      side: BorderSide(color: accentColor.withOpacity(0.3)),
                    ),
                    onPressed: () => Navigator.pop(context),
                    child: const Text("我知道了", style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // --- TAB 3: SPECTRUM TAB ---
  Widget _buildSpectrumTab() {
    if (_result == null) {
      return const Center(
        child: Text(
          "请先在【测磅】页面录音分析数据！",
          style: TextStyle(color: Colors.white30, fontSize: 16),
        ),
      );
    }

    // Local Helper to extract downsampled points
    List<FlSpot> getSpots(AudioResult data) {
      final freqs = data.freqs;
      final mags = data.mags;
      List<FlSpot> spots = [];
      final minIdx = freqs.indexWhere((f) => f >= 500.0);
      final maxIdx = freqs.indexWhere((f) => f >= 3500.0);
      if (minIdx != -1 && maxIdx != -1) {
        double maxMag = 0.0;
        for (int i = minIdx; i < maxIdx; i++) {
          if (mags[i] > maxMag) maxMag = mags[i];
        }
        
        final step = ((maxIdx - minIdx) / 150).ceil();
        for (int i = minIdx; i < maxIdx; i += step) {
          final normMag = maxMag > 0 ? mags[i] / maxMag : 0.0;
          spots.add(FlSpot(freqs[i], normMag));
        }
      }
      return spots;
    }

    Widget buildModalTextItem({required String title, required String desc}) {
      List<Widget> children = [
        Text(
          title,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF00F2FE)),
        ),
        const SizedBox(height: 6),
      ];

      final lines = desc.split('\n');
      for (var line in lines) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        final isEquation = trimmed.startsWith('LATEX:');
        if (isEquation) {
          final tex = trimmed.substring(6);
          children.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6.0),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.025),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white.withOpacity(0.05)),
                ),
                child: Math.tex(
                  tex,
                  mathStyle: MathStyle.display,
                  textStyle: const TextStyle(
                    color: Colors.cyanAccent,
                    fontSize: 14.5,
                  ),
                ),
              ),
            ),
          );
        } else {
          children.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2.0),
              child: Text(
                line,
                style: const TextStyle(fontSize: 11, color: Colors.white70, height: 1.45),
              ),
            ),
          );
        }
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      );
    }

    List<FlSpot> getSpotsForMags(Float32List mags, Float32List freqs) {
      List<FlSpot> spots = [];
      final minIdx = freqs.indexWhere((f) => f >= 500.0);
      final maxIdx = freqs.indexWhere((f) => f >= 3500.0);
      if (minIdx != -1 && maxIdx != -1) {
        double maxMag = 0.0;
        for (int i = minIdx; i < maxIdx; i++) {
          if (mags[i] > maxMag) maxMag = mags[i];
        }
        
        final step = ((maxIdx - minIdx) / 150).ceil();
        for (int i = minIdx; i < maxIdx; i += step) {
          final normMag = maxMag > 0 ? mags[i] / maxMag : 0.0;
          spots.add(FlSpot(freqs[i], normMag));
        }
      }
      return spots;
    }

    final data = _result!.center;
    final centerSpots = getSpots(data);
    final topSpots = _result!.top != null ? getSpots(_result!.top!) : <FlSpot>[];
    final sideSpots = _result!.side != null ? getSpots(_result!.side!) : <FlSpot>[];

    List<LineChartBarData> lineBarsData = [];

    if (_result!.top != null || _result!.side != null) {
      // Multi-point Mode: Render Center, Top, Side
      lineBarsData.add(
        LineChartBarData(
          spots: centerSpots,
          isCurved: true,
          color: const Color(0xFF00F2FE),
          barWidth: 3,
          isStrokeCapRound: true,
          dotData: const FlDotData(show: false),
          belowBarData: BarAreaData(
            show: true,
            gradient: LinearGradient(
              colors: [
                const Color(0xFF00F2FE).withOpacity(0.15),
                const Color(0xFF00F2FE).withOpacity(0.0),
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
        ),
      );

      if (topSpots.isNotEmpty) {
        lineBarsData.add(
          LineChartBarData(
            spots: topSpots,
            isCurved: true,
            color: Colors.pinkAccent,
            barWidth: 2,
            isStrokeCapRound: true,
            dotData: const FlDotData(show: false),
          ),
        );
      }

      if (sideSpots.isNotEmpty) {
        lineBarsData.add(
          LineChartBarData(
            spots: sideSpots,
            isCurved: true,
            color: Colors.greenAccent,
            barWidth: 2,
            isStrokeCapRound: true,
            dotData: const FlDotData(show: false),
          ),
        );
      }
    } else {
      // Single-point Mode: Render average Center and individual taps
      final List<Color> tapColors = [
        Colors.orangeAccent.withOpacity(0.4),
        Colors.purpleAccent.withOpacity(0.4),
        Colors.tealAccent.withOpacity(0.4),
      ];

      for (int t = 0; t < data.tapMags.length; t++) {
        final List<FlSpot> tapSpots = getSpotsForMags(data.tapMags[t], data.freqs);
        if (tapSpots.isNotEmpty) {
          lineBarsData.add(
            LineChartBarData(
              spots: tapSpots,
              isCurved: true,
              color: tapColors[t % tapColors.length],
              barWidth: 1.5,
              isStrokeCapRound: true,
              dotData: const FlDotData(show: false),
            ),
          );
        }
      }

      // Bold average Cyan line
      lineBarsData.add(
        LineChartBarData(
          spots: centerSpots,
          isCurved: true,
          color: const Color(0xFF00F2FE),
          barWidth: 3.5,
          isStrokeCapRound: true,
          dotData: const FlDotData(show: false),
          belowBarData: BarAreaData(
            show: true,
            gradient: LinearGradient(
              colors: [
                const Color(0xFF00F2FE).withOpacity(0.12),
                const Color(0xFF00F2FE).withOpacity(0.0),
              ],
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "声学频谱图",
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          const Text(
            "展示球拍敲击声在频域上的能量分布。支持单次录音中多次敲击频谱的重叠对比或多点信号对比。",
            style: TextStyle(color: Colors.white30, fontSize: 12),
          ),
          const SizedBox(height: 15),

          // Legends for active graphs
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (_result!.top != null || _result!.side != null) ...[
                  _buildLegendItem("中心点 (甜区)", const Color(0xFF00F2FE)),
                  if (_result!.top != null) ...[
                    const SizedBox(width: 15),
                    _buildLegendItem("拍头 (12点)", Colors.pinkAccent),
                  ],
                  if (_result!.side != null) ...[
                    const SizedBox(width: 15),
                    _buildLegendItem("拍侧 (对角线)", Colors.greenAccent),
                  ],
                ] else ...[
                  _buildLegendItem("平均频谱", const Color(0xFF00F2FE)),
                  if (data.tapMags.isNotEmpty) ...[
                    const SizedBox(width: 15),
                    _buildLegendItem("敲击一", Colors.orangeAccent),
                  ],
                  if (data.tapMags.length > 1) ...[
                    const SizedBox(width: 15),
                    _buildLegendItem("敲击二", Colors.purpleAccent),
                  ],
                  if (data.tapMags.length > 2) ...[
                    const SizedBox(width: 15),
                    _buildLegendItem("敲击三", Colors.tealAccent),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Chart Container
          _buildGlassCard(
            child: SizedBox(
              height: 250,
              child: LineChart(
                LineChartData(
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: true,
                    horizontalInterval: 0.2,
                    verticalInterval: 500,
                    getDrawingHorizontalLine: (value) => FlLine(
                      color: Colors.white.withOpacity(0.04),
                      strokeWidth: 1,
                    ),
                    getDrawingVerticalLine: (value) => FlLine(
                      color: Colors.white.withOpacity(0.04),
                      strokeWidth: 1,
                    ),
                  ),
                  titlesData: FlTitlesData(
                    show: true,
                    rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 22,
                        interval: 1000,
                        getTitlesWidget: (value, meta) {
                          return Text(
                            "${value.toStringAsFixed(0)}Hz",
                            style: const TextStyle(color: Colors.white30, fontSize: 10),
                          );
                        },
                      ),
                    ),
                    leftTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  minX: 500,
                  maxX: 3500,
                  minY: 0,
                  maxY: 1.1,
                  lineBarsData: lineBarsData,
                  // Highlight vertical lines for matched modes of center channel
                  extraLinesData: ExtraLinesData(
                    verticalLines: data.matchedPeaks.map((peak) {
                      Color color = Colors.amber.withOpacity(0.6);
                      if (peak.name.contains("f1")) color = const Color(0xFF00F2FE).withOpacity(0.8);
                      if (peak.name.contains("f2")) color = Colors.greenAccent.withOpacity(0.8);
                      if (peak.name.contains("f4")) color = Colors.pinkAccent.withOpacity(0.8);
                      
                      return VerticalLine(
                        x: peak.freq,
                        color: color,
                        strokeWidth: 1.5,
                        dashArray: [4, 4],
                        label: VerticalLineLabel(
                          show: true,
                          alignment: Alignment.topRight,
                          style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.bold),
                          labelResolver: (line) => peak.name.split(" ")[0],
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),

          // Peak List Table
          _buildGlassCard(
            child: Column(
              children: [
                const Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text("模态峰", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    Text("观测频率", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    Text("倍频比", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  ],
                ),
                const Divider(color: Colors.white12, height: 20),
                ...data.matchedPeaks.map((peak) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4.0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(peak.name, style: const TextStyle(color: Colors.white70)),
                        Text("${peak.freq.toStringAsFixed(1)} Hz", style: const TextStyle(fontWeight: FontWeight.bold)),
                        Text(peak.ratio == 1.0 ? "1.000 (基频)" : peak.ratio.toStringAsFixed(3), style: const TextStyle(color: Colors.white30)),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
          const SizedBox(height: 20),

          // Modal Vibration Analysis & Derivations from Research Papers
          _buildGlassCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.menu_book_rounded, color: Color(0xFF00F2FE), size: 20),
                    SizedBox(width: 8),
                    Text(
                      "多点声学振动模态理论与论文推导",
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const Divider(color: Colors.white12, height: 16),
                const Text(
                  "根据 2014年《Understanding the Dynamic Behaviour of a Tennis Racket》与 2001年《Measurements of string tension in a tennis racket》论文实测建模：",
                  style: TextStyle(fontSize: 11, color: Colors.white30),
                ),
                const SizedBox(height: 12),
                buildModalTextItem(
                  title: "1. 为什么不同受击位置的能量分布不同？",
                  desc: "弦面在空间中是连续分布的二维简正模态。敲击某个位置时，如果该位置恰好处于某阶模态的【波节线（Node Line）】上，该模态就不会被激发；而处于【波腹（Anti-node）】时，能量会被无限放大。\n"
                      "• 中心甜区受击：主要激发 S1 (0,1) 同心单腹振动，其能量主峰 f1 极大，但非对称 S2 (1,1) 由于节线贯穿中心而完全消失。\n"
                      "• 拍侧（3点）受击：完美的激发了 S2 (1,1) 模态的波腹（左高右低反向振动），因此 f2 峰最为清晰强烈，而 S1 则被大量抑制。\n"
                      "• 拍头（12点）受击：由于贴近边界，高阶对称模态 S4 (0,2) 的径向波节线发生偏移，因此 f4 峰显露。",
                ),
                const SizedBox(height: 10),
                buildModalTextItem(
                  title: "2. 弦床真实张力理论计算公式 (Eq. 11)",
                  desc: "根据 R. Cross 论文，椭圆膜的边界波方程满足 Mathieu 变系数方程组：\n"
                      "LATEX:f_E = \\left[\\frac{k_1}{2\\pi}\\right] \\times \\sqrt{\\frac{F}{\\sigma}}\n"
                      "将羽毛球拍物理边界代入，等效弦长 L_eff = √A，可推出平均张力与基频关系：\n"
                      "LATEX:T = 4 \\times \\mu \\times L_{\\text{eff}}^2 \\times f_1^2 \\times \\left[\\frac{N}{N-1}\\right]\n"
                      "这是我们算法计算实测物理力学张力的科学根本基础。",
                ),
                const SizedBox(height: 10),
                buildModalTextItem(
                  title: "3. 横竖线张力分裂 (Rayleigh-Ritz)",
                  desc: "横竖线的不对称性源自椭圆长短轴比 (H/W)。基于瑞利-里兹频偏分裂：\n"
                      "LATEX:\\left(\\frac{f_2}{f_1}\\right)^2 = A_{\\text{coeff}} + B_{\\text{coeff}} \\times \\left(\\frac{T_{\\text{cross}}}{T_{\\text{main}}}\\right)\n"
                      "其中 B_coeff = (H_eff / W_eff)² 为几何系数。通过拍侧提取出的 f2 频率与中点 f1，即可直接求解横竖张力之比，这也是本软件多点传感器融合解算器关键理论依据。",
                ),
              ],
            ),
          ),
          const SizedBox(height: 30),
        ],
      ),
    );
  }

  // --- TAB 4: RACKETS TAB (My Rackets) ---
  Widget _buildRacketsTab() {
    if (_viewingRacketId != null) {
      return _buildRacketDetailView(_viewingRacketId!);
    }
    
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                "球拍包档案",
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF00F2FE),
                  foregroundColor: const Color(0xFF0B0D19),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                ),
                onPressed: _showAddRacketDialog,
                icon: const Icon(Icons.add_circle_outline_rounded, size: 16),
                label: const Text("新增球拍", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          const Text(
            "记录多支球拍的穿线配置，跟踪长期物理跑磅（衰减）状态。",
            style: TextStyle(color: Colors.white30, fontSize: 12),
          ),
          const SizedBox(height: 25),
          
          if (_rackets.isEmpty) ...[
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 40),
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.02),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: Colors.white.withOpacity(0.04)),
                ),
                child: const Column(
                  children: [
                    Icon(Icons.inventory_2_outlined, size: 48, color: Colors.white24),
                    SizedBox(height: 16),
                    Text(
                      "您的拍包里空空如也",
                      style: TextStyle(color: Colors.white60, fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: 6),
                    Text(
                      "点击右上方「新增球拍」按键录入您的球拍信息吧！",
                      style: TextStyle(color: Colors.white24, fontSize: 12),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: _rackets.length,
              separatorBuilder: (context, index) => const SizedBox(height: 15),
              itemBuilder: (context, index) {
                final racket = _rackets[index];
                final history = racket["history"] as List<dynamic>;
                
                double? latestTension;
                double healthPercent = 100.0;
                
                if (history.isNotEmpty) {
                  final latestRecord = history.last;
                  latestTension = latestRecord["avgTension"] as double;
                  
                  final target = racket["targetTension"] as double;
                  healthPercent = (latestTension / target) * 100.0;
                  healthPercent = healthPercent.clamp(0.0, 100.0);
                }
                
                return GestureDetector(
                  onTap: () {
                    setState(() {
                      _viewingRacketId = racket["id"] as String;
                    });
                  },
                  child: _buildGlassCard(
                    child: Row(
                      children: [
                        // Racket icon decoration
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: const Color(0xFF00F2FE).withOpacity(0.05),
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0xFF00F2FE).withOpacity(0.15)),
                          ),
                          child: const Icon(Icons.sports_tennis_rounded, color: Color(0xFF00F2FE), size: 24),
                        ),
                        const SizedBox(width: 16),
                        
                        // Text info
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                racket["name"] as String,
                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                "${racket['model']} | ${racket['stringModel']}",
                                style: const TextStyle(fontSize: 11, color: Colors.white30),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Text(
                                    "初始目标: ${racket['targetTension']} 磅",
                                    style: const TextStyle(fontSize: 11, color: Colors.white54),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    "最近测磅: ${latestTension != null ? latestTension.toStringAsFixed(1) + ' 磅' : '无'}",
                                    style: const TextStyle(fontSize: 11, color: Colors.white54),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        
                        // Circular Health Arc (WOW factor)
                        const SizedBox(width: 10),
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 50,
                              height: 50,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  CircularProgressIndicator(
                                    value: history.isEmpty ? 1.0 : healthPercent / 100.0,
                                    backgroundColor: Colors.white.withOpacity(0.05),
                                    valueColor: AlwaysStoppedAnimation<Color>(
                                      history.isEmpty
                                          ? const Color(0xFF00F2FE).withOpacity(0.3)
                                          : (healthPercent > 90
                                              ? const Color(0xFF00F2FE)
                                              : (healthPercent > 80 ? Colors.greenAccent : Colors.orangeAccent)),
                                    ),
                                    strokeWidth: 4,
                                  ),
                                  Text(
                                    latestTension != null
                                        ? latestTension.toStringAsFixed(1)
                                        : "-",
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w900,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              latestTension != null ? "健康度 ${healthPercent.toStringAsFixed(0)}%" : "健康度 -",
                              style: const TextStyle(fontSize: 9, color: Colors.white30),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRacketDetailView(String racketId) {
    final racket = _rackets.firstWhere((r) => r["id"] == racketId, orElse: () => null);
    if (racket == null) {
      return const Center(child: Text("找不到该球拍数据"));
    }
    
    final history = racket["history"] as List<dynamic>;
    
    // Construct chart spots
    List<FlSpot> spotsAvg = [];
    List<FlSpot> spotsMain = [];
    List<FlSpot> spotsCross = [];
    
    for (int i = 0; i < history.length; i++) {
      final h = history[i];
      final avg = h["avgTension"] as double;
      final main = h["mainTension"] as double;
      final cross = h["crossTension"] as double;
      spotsAvg.add(FlSpot(i.toDouble(), avg));
      spotsMain.add(FlSpot(i.toDouble(), main));
      spotsCross.add(FlSpot(i.toDouble(), cross));
    }
    
    double minY = 15.0;
    double maxY = 35.0;
    if (history.isNotEmpty) {
      double maxVal = racket["targetTension"] as double;
      double minVal = 30.0;
      for (var h in history) {
        final avg = h["avgTension"] as double;
        final main = h["mainTension"] as double;
        final cross = h["crossTension"] as double;
        if (avg > maxVal) maxVal = avg;
        if (main > maxVal) maxVal = main;
        if (cross > maxVal) maxVal = cross;
        
        if (avg < minVal) minVal = avg;
        if (main < minVal) minVal = main;
        if (cross < minVal) minVal = cross;
      }
      minY = (minVal - 2.0).clamp(10.0, 40.0);
      maxY = (maxVal + 2.0).clamp(15.0, 45.0);
    }
    
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Back button
          TextButton.icon(
            onPressed: () {
              setState(() {
                _viewingRacketId = null;
              });
            },
            icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF00F2FE), size: 18),
            label: const Text("返回我的拍包", style: TextStyle(color: Color(0xFF00F2FE), fontWeight: FontWeight.bold)),
          ),
          const SizedBox(height: 15),
          
          // Header info
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      racket["name"] as String,
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      "型号: ${racket['model']} | 穿线: ${racket['stringModel']} (目标 ${racket['targetTension']} 磅)",
                      style: const TextStyle(fontSize: 12, color: Colors.white30),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.delete_forever_rounded, color: Colors.redAccent),
                tooltip: '注销该球拍档案',
                onPressed: () => _deleteRacket(racketId),
              ),
            ],
          ),
          const SizedBox(height: 25),
          
          // Line chart visualization card
          if (history.length < 2) ...[
            _buildGlassCard(
              child: Container(
                height: 200,
                alignment: Alignment.center,
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.show_chart_rounded, color: Colors.white24, size: 36),
                    SizedBox(height: 12),
                    Text(
                      "数据不足以绘制衰减折线",
                      style: TextStyle(color: Colors.white54, fontSize: 13, fontWeight: FontWeight.bold),
                    ),
                    SizedBox(height: 4),
                    Text(
                      "请多次测磅并保存归档（至少2条记录）以展示趋势分析。",
                      style: TextStyle(color: Colors.white24, fontSize: 11),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            const Text(
              "张力流失跑磅曲线 (Tension Decay Curve)",
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white70),
            ),
            const SizedBox(height: 8),
            // Legends
            Row(
              children: [
                _buildLegendItem("整体均值", const Color(0xFF00F2FE)),
                const SizedBox(width: 15),
                _buildLegendItem("竖线 (Main)", const Color(0xFF4FACFE)),
                const SizedBox(width: 15),
                _buildLegendItem("横线 (Cross)", Colors.purpleAccent),
              ],
            ),
            const SizedBox(height: 20),
            _buildGlassCard(
              child: SizedBox(
                height: 220,
                child: LineChart(
                  LineChartData(
                    gridData: FlGridData(
                      show: true,
                      drawVerticalLine: true,
                      horizontalInterval: 1.0,
                      verticalInterval: 1.0,
                      getDrawingHorizontalLine: (value) => FlLine(
                        color: Colors.white.withOpacity(0.04),
                        strokeWidth: 1,
                      ),
                      getDrawingVerticalLine: (value) => FlLine(
                        color: Colors.white.withOpacity(0.04),
                        strokeWidth: 1,
                      ),
                    ),
                    titlesData: FlTitlesData(
                      show: true,
                      rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 35,
                          interval: 1.0,
                          getTitlesWidget: (value, meta) {
                            return Text(
                              "${value.toStringAsFixed(0)}磅",
                              style: const TextStyle(color: Colors.white30, fontSize: 9),
                            );
                          },
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 22,
                          interval: 1.0,
                          getTitlesWidget: (value, meta) {
                            final idx = value.toInt();
                            if (idx >= 0 && idx < history.length) {
                              final dateStr = history[idx]["date"] as String;
                              final date = DateTime.tryParse(dateStr);
                              if (date != null) {
                                return Text(
                                  "${date.month}/${date.day}",
                                  style: const TextStyle(color: Colors.white30, fontSize: 9),
                                );
                              }
                            }
                            return const Text("");
                          },
                        ),
                      ),
                    ),
                    borderData: FlBorderData(show: false),
                    minX: 0,
                    maxX: (history.length - 1).toDouble(),
                    minY: minY,
                    maxY: maxY,
                    lineBarsData: [
                      // Average Tension
                      LineChartBarData(
                        spots: spotsAvg,
                        isCurved: true,
                        color: const Color(0xFF00F2FE),
                        barWidth: 3,
                        dotData: const FlDotData(show: true),
                      ),
                      // Main Tension
                      LineChartBarData(
                        spots: spotsMain,
                        isCurved: true,
                        color: const Color(0xFF4FACFE),
                        barWidth: 2,
                        dashArray: [4, 4],
                        dotData: const FlDotData(show: true),
                      ),
                      // Cross Tension
                      LineChartBarData(
                        spots: spotsCross,
                        isCurved: true,
                        color: Colors.purpleAccent,
                        barWidth: 2,
                        dashArray: [4, 4],
                        dotData: const FlDotData(show: true),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 25),
          
          // History records table list
          const Text("测磅历史明细", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.white70)),
          const SizedBox(height: 12),
          
          if (history.isEmpty) ...[
            const Center(child: Text("暂无测磅归档记录", style: TextStyle(color: Colors.white24, fontSize: 13))),
          ] else ...[
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: history.length,
              separatorBuilder: (context, index) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                // Reverse list to show newest on top
                final hIdx = history.length - 1 - index;
                final h = history[hIdx];
                final date = DateTime.tryParse(h["date"] as String) ?? DateTime.now();
                
                return _buildGlassCard(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            "${date.year}年${date.month}月${date.day}日 ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}",
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white70),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              Text(
                                "实测: ${(h['avgTension'] as double).toStringAsFixed(1)} 磅",
                                style: const TextStyle(fontSize: 11, color: Color(0xFF00F2FE), fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                "(横:${(h['crossTension'] as double).toStringAsFixed(1)} / 竖:${(h['mainTension'] as double).toStringAsFixed(1)})",
                                style: const TextStyle(fontSize: 10, color: Colors.white30),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            "均匀度: ${(h['uniformityScore'] as double).toStringAsFixed(0)}分 | 衰减Q率: ${(h['decayRate'] as double).toStringAsFixed(1)}",
                            style: const TextStyle(fontSize: 10, color: Colors.white24),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline_rounded, color: Colors.white30, size: 18),
                        onPressed: () => _deleteRecord(racketId, hIdx),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
          const SizedBox(height: 30),
        ],
      ),
    );
  }

  Widget _buildLegendItem(String label, Color color) {
    return Row(
      children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text(label, style: const TextStyle(color: Colors.white54, fontSize: 11)),
      ],
    );
  }

  void _deleteRacket(String racketId) async {
    bool? confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF14182E),
        title: const Text("确认注销档案"),
        content: const Text("您确定要永久注销并删除这支球拍的所有测磅和穿线历史记录吗？"),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text("取消", style: TextStyle(color: Colors.white70)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text("注销档案", style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    
    if (confirm == true) {
      setState(() {
        _rackets.removeWhere((r) => r["id"] == racketId);
        _viewingRacketId = null;
        if (_selectedRacketIdToSave == racketId) {
          _selectedRacketIdToSave = _rackets.isNotEmpty ? _rackets.first["id"] as String : null;
        }
      });
      await _saveRackets();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("球拍档案已永久注销。")),
      );
    }
  }
  void _showCalibrationFeedbackDialog() {
    final targetTensionController = TextEditingController(text: _result?.center != null ? _result!.center.tensionLbs.toStringAsFixed(1) : "25.0");
    final now = DateTime.now();
    final dateController = TextEditingController(text: "${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}");
    
    showDialog(
      context: context,
      builder: (BuildContext ctx) {
        return AlertDialog(
          backgroundColor: const Color(0xFF14182E),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFF00F2FE), width: 1.5),
          ),
          title: const Row(
            children: [
              Icon(Icons.feedback_rounded, color: Color(0xFF00F2FE)),
              SizedBox(width: 10),
              Text(
                "反馈校准数据",
                style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                "请输入拉线时设定的实际磅数和拉线日期，我们将生成包含物理数据的校准 JSON 用于后台算法优化：",
                style: TextStyle(color: Colors.white70, fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: targetTensionController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: "拉线磅数 (lbs)",
                  labelStyle: TextStyle(color: Color(0xFF00F2FE)),
                  enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                  focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: Color(0xFF00F2FE))),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: dateController,
                keyboardType: TextInputType.datetime,
                style: const TextStyle(color: Colors.white),
                decoration: const InputDecoration(
                  labelText: "拉线日期 (YYYY-MM-DD)",
                  labelStyle: TextStyle(color: Color(0xFF00F2FE)),
                  enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Colors.white24)),
                  focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: Color(0xFF00F2FE))),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                "生成的 JSON 包含：线径、拍型、测量频率。点击生成后会自动复制到您的剪贴板，并打开浏览器 GitHub Issues 页面，您直接发帖粘贴即可！",
                style: TextStyle(color: Colors.white30, fontSize: 10, height: 1.3),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text("取消", style: TextStyle(color: Colors.white54)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF00F2FE),
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () {
                final double? machineTension = double.tryParse(targetTensionController.text);
                
                double f2Freq = 0.0;
                if (_result?.center != null) {
                  for (var peak in _result!.center.matchedPeaks) {
                    if (peak.name == "f2 (1,1)") {
                      f2Freq = peak.freq;
                    }
                  }
                }
                
                final feedbackData = {
                  "version": UpdateService.currentVersion,
                  "shape": _shapeType,
                  "string": _stringModel,
                  "custom_diameter": _diameterController.text,
                  "custom_density": _densityController.text,
                  "custom_leff": _lEffController.text,
                  "f1": _result?.center != null ? _result!.center.f1 : 0.0,
                  "f2": f2Freq,
                  "calculated_lbs": _result?.center != null ? _result!.center.tensionLbs : 0.0,
                  "stringing_tension_lbs": machineTension ?? 0.0,
                  "stringing_date": dateController.text,
                };
                final jsonString = jsonEncode(feedbackData);
                Clipboard.setData(ClipboardData(text: jsonString));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("校准 JSON 已成功复制到剪贴板！")),
                );
                Navigator.of(ctx).pop();
                
                // Copy issues link and open in browser
                Clipboard.setData(const ClipboardData(text: "https://github.com/yin8ruo/Tensity/issues"));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text("Issues 链接已复制，可前往浏览器打开贴入反馈。")),
                );
              },
              child: const Text("复制并前往反馈", style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        );
      },
    );
  }
  void _deleteRecord(String racketId, int recordIndex) async {
    setState(() {
      for (var racket in _rackets) {
        if (racket["id"] == racketId) {
          (racket["history"] as List<dynamic>).removeAt(recordIndex);
        }
      }
    });
    await _saveRackets();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text("已删除该条测磅记录。")),
    );
  }

  void _showAddRacketDialog() {
    final nameController = TextEditingController();
    final modelController = TextEditingController();
    String tempStringModel = _stringModels.contains("默认 (0.66mm尼龙线)") && _stringModels.length > 1 ? _stringModels[1] : "默认 (0.66mm尼龙线)";
    final targetController = TextEditingController(text: "25.0");
    
    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF14182E),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: const Text("新增球拍档案", style: TextStyle(fontWeight: FontWeight.bold)),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameController,
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: "球拍别名 (如: 天斧100ZZ #1)",
                        labelStyle: TextStyle(color: Colors.white30, fontSize: 13),
                        focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFF00F2FE))),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: modelController,
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: "球拍型号 (如: Yonex Astrox 100ZZ)",
                        labelStyle: TextStyle(color: Colors.white30, fontSize: 13),
                        focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFF00F2FE))),
                      ),
                    ),
                    const SizedBox(height: 15),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text("穿线型号: ", style: TextStyle(color: Colors.white70, fontSize: 13)),
                        DropdownButton<String>(
                          value: tempStringModel,
                          dropdownColor: const Color(0xFF14182E),
                          items: _stringModels.map((model) {
                            return DropdownMenuItem(
                              value: model,
                              child: Text(model, style: const TextStyle(fontSize: 13)),
                            );
                          }).toList(),
                          onChanged: (val) {
                            if (val != null) {
                              setDialogState(() {
                                tempStringModel = val;
                              });
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: targetController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      style: const TextStyle(color: Colors.white),
                      decoration: const InputDecoration(
                        labelText: "初始拉线目标磅数 (lbs)",
                        labelStyle: TextStyle(color: Colors.white30, fontSize: 13),
                        focusedBorder: UnderlineInputBorder(borderSide: BorderSide(color: Color(0xFF00F2FE))),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text("取消", style: TextStyle(color: Colors.white70)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00F2FE),
                    foregroundColor: const Color(0xFF0B0D19),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () async {
                    if (nameController.text.trim().isEmpty) return;
                    final target = double.tryParse(targetController.text) ?? 25.0;
                    final name = nameController.text.trim();
                    final model = modelController.text.trim().isEmpty ? name : modelController.text.trim();
                    
                    await _addRacket(name, model, tempStringModel, target);
                    Navigator.of(ctx).pop();
                  },
                  child: const Text("保存", style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            );
          },
        );
      },
    );
  }

  // --- GLASS CARD WRAPPER ---
  Widget _buildGlassCard({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF14182E).withOpacity(0.6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.06)),
      ),
      child: child,
    );
  }
}
