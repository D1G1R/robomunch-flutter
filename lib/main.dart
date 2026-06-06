import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:permission_handler/permission_handler.dart';

void main() {
  runApp(const RoboMunchApp());
}

class RoboMunchApp extends StatelessWidget {
  const RoboMunchApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RoboMunch',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.transparent,
        fontFamily: 'Georgia',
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
  // --- AĞ AYARLARI ---
  // LÜTFEN BURAYI KENDİ BİLGİSAYARININ YEREL IP ADRESİ İLE DEĞİŞTİR (Örn: 192.168.1.45)
  final String baseUrl = "http://192.168.1.101:8000"; 

  // --- KONTROLCÜLER VE DURUMLAR ---
  final TextEditingController _promptController = TextEditingController();
  final TextEditingController _chatController = TextEditingController();
  final ScrollController _chatScrollController = ScrollController();

  Uint8List? _generatedImageBytes;
  bool _isGeneratingImage = false;
  
  List<Map<String, String>> _chatMessages = [
    {"role": "system", "text": "Start a conversation with RoboMunch!"}
  ];
  
  // SES DEĞİŞKENLERİ
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _isListening = false;
  bool _speechEnabled = false;

  @override
  void initState() {
    super.initState();
    _initSpeech();
  }

  // --- SES (VOICE INPUT) İŞLEMLERİ ---
  
  void _initSpeech() async {
    // Önce mikrofon izni iste
    await Permission.microphone.request();
    // Sonra paketi başlat
    _speechEnabled = await _speech.initialize(
      onStatus: (status) {
        if (status == 'done' || status == 'notListening') {
          setState(() => _isListening = false);
        }
      },
      onError: (errorNotification) {
        print('Error: $errorNotification');
        setState(() => _isListening = false);
      },
    );
    setState(() {});
  }

  void _listen() async {
    // Sadece paket hazırsa ve dinlemiyorsa başlat
    if (_speechEnabled && !_isListening) {
      setState(() => _isListening = true);
      await _speech.listen(
        onResult: (result) {
          setState(() {
            _chatController.text = result.recognizedWords;
          });
        },
      );
    } 
    // Dinliyorsa durdur
    else if (_isListening) {
      await _speech.stop();
      setState(() => _isListening = false);
    } 
    // İzin verilmemişse uyar
    else {
      _showSnackBar("Microphone permission denied or speech not initialized.");
    }
  }


  // --- HTTP İSTEKLERİ ---
  
  Future<void> _sendMessage() async {
    String text = _chatController.text.trim();
    if (text.isEmpty) return;

    // Mesaj gönderildiğinde dinlemeyi otomatik durdur
    if (_isListening) {
       _speech.stop();
       setState(() => _isListening = false);
    }

    setState(() {
      _chatMessages.add({"role": "user", "text": text});
      _chatController.clear();
    });
    _scrollToBottom();

    try {
      final response = await http.post(
        Uri.parse('$baseUrl/chat'),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({"message": text}),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        setState(() {
          _chatMessages.add({"role": "bot", "text": data["reply"]});
        });
      } else {
        setState(() {
          _chatMessages.add({"role": "bot", "text": "Error connecting to bot."});
        });
      }
    } catch (e) {
      setState(() {
        _chatMessages.add({"role": "bot", "text": "Error connecting to backend."});
      });
    }
    _scrollToBottom();
  }

  Future<void> _generateImage() async {
    String promptText = _promptController.text.trim();
    if (promptText.isEmpty) return;

    setState(() {
      _isGeneratingImage = true;
      _generatedImageBytes = null;
    });

    try {
      final response = await http.post(
        Uri.parse('$baseUrl/paint'),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({"prompt": promptText}),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        setState(() {
          _generatedImageBytes = base64Decode(data["image_b64"]);
          _isGeneratingImage = false;
        });
      } else {
        setState(() {
          _isGeneratingImage = false;
        });
        _showSnackBar("Error generating image.");
      }
    } catch (e) {
      setState(() {
        _isGeneratingImage = false;
      });
      _showSnackBar("Error connecting to backend.");
    }
  }

  Future<void> _colorizeImage() async {
    if (_generatedImageBytes == null) {
      _showSnackBar("Please generate an image first!");
      return;
    }

    setState(() {
      _isGeneratingImage = true;
    });

    try {
      String base64Image = base64Encode(_generatedImageBytes!);
      
      // LÜTFEN BURAYA KENDİ AZURE IP ADRESİNİ YAZ
      final String resolutionUrl = "http://20.86.4.187/get/resolution";
      
      final resResponse = await http.post(
        Uri.parse(resolutionUrl),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({"image_b64": base64Image}),
      );

      if (resResponse.statusCode == 200) {
        final resData = jsonDecode(resResponse.body);
        _showSnackBar("Cloud Info: Image is ${resData['width']}x${resData['height']}");
      }

      // LÜTFEN BURAYA KENDİ AZURE IP ADRESİNİ YAZ
      final String cloudUrl = "http://20.86.4.187/convert/grayscale";

      final response = await http.post(
        Uri.parse(cloudUrl),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode({"image_b64": base64Image}),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        setState(() {
          _generatedImageBytes = base64Decode(data["image_b64"]); 
          _isGeneratingImage = false;
        });
      } else {
        setState(() => _isGeneratingImage = false);
        _showSnackBar("Cloud Server Error!");
      }
    } catch (e) {
      setState(() => _isGeneratingImage = false);
      _showSnackBar("Failed to connect to the cloud server.");
    }
  }

  // --- YARDIMCI FONKSİYONLAR ---
  
  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (_chatScrollController.hasClients) {
        _chatScrollController.animateTo(
          _chatScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showSnackBar(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  // --- ARAYÜZ (UI) OLUŞTURMA ---

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF000000), Color(0xFFB88A70)],
        ),
      ),
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          title: RichText(
            text: const TextSpan(
              style: TextStyle(fontFamily: 'Times New Roman', fontSize: 30),
              children: [
                TextSpan(text: 'ROBO', style: TextStyle(color: Colors.white)),
                TextSpan(text: 'MUNCH', style: TextStyle(color: Color(0xFFF3A010), fontSize: 22, letterSpacing: 1.0)),
              ],
            ),
          ),
          centerTitle: true,
        ),
        body: SelectionArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // --- ART STUDIO BÖLÜMÜ ---
                  const Text('Art Studio', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, color: Colors.white, letterSpacing: 1.0)),
                  const SizedBox(height: 10),
                  
                  // Image Output Box
                  Container(
                    height: 200,
                    decoration: BoxDecoration(
                      color: const Color(0xFF110906),
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Center(
                      child: _isGeneratingImage 
                        ? const Text('Generating image... Please wait.', style: TextStyle(color: Colors.grey, fontStyle: FontStyle.italic))
                        : _generatedImageBytes != null 
                          ? Image.memory(_generatedImageBytes!, fit: BoxFit.cover, width: double.infinity)
                          : const Text('Generated image will appear here', style: TextStyle(color: Colors.grey, fontStyle: FontStyle.italic)),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Prompt Input ve Paint Butonu
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF5A1F07), Color(0xFF180903)]),
                      borderRadius: BorderRadius.circular(20),
                      boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.5), blurRadius: 10, offset: const Offset(0, 5))],
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _promptController,
                            maxLines: 3,
                            style: const TextStyle(color: Color(0xFFD8C2B1)),
                            decoration: const InputDecoration(
                              hintText: 'Type your prompt here.',
                              hintStyle: TextStyle(color: Color(0xFF8C7365)),
                              border: InputBorder.none,
                            ),
                            onSubmitted: (_) => _generateImage(),
                          ),
                        ),
                        GestureDetector(
                          onTap: _generateImage,
                          child: Container(
                            width: 40, height: 40,
                            decoration: BoxDecoration(
                              color: const Color(0xFF2A1610),
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white.withOpacity(0.4), width: 1.5),
                              boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.5), blurRadius: 5)],
                            ),
                            child: const Icon(Icons.brush, color: Colors.white, size: 20),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Colorize Butonu (Task 2 İçin)
                  Center(
                    child: ElevatedButton(
                      onPressed: _colorizeImage, 
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF5A1F07),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                      ),
                      child: const Text('colorize', style: TextStyle(color: Colors.white)),
                    ),
                  ),
                  
                  const Divider(height: 40, thickness: 1, color: Colors.black38),

                  // --- CHAT STUDIO BÖLÜMÜ ---
                  const Text('Chat Studio', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, color: Colors.white, letterSpacing: 1.0)),
                  const SizedBox(height: 10),

                  // Chat Output Box
                  Container(
                    height: 180,
                    padding: const EdgeInsets.all(15),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF5A1F07), Color(0xFF180903)]),
                      borderRadius: BorderRadius.circular(15),
                      boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.5), blurRadius: 10, offset: const Offset(0, 5))],
                    ),
                    child: ListView.builder(
                      controller: _chatScrollController,
                      itemCount: _chatMessages.length,
                      itemBuilder: (context, index) {
                        final msg = _chatMessages[index];
                        if (msg["role"] == "system") {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8.0),
                            child: SelectableText(msg["text"]!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey, fontSize: 12)),
                          );
                        }
                        bool isUser = msg["role"] == "user";
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8.0),
                          child: SelectableText.rich(
                            TextSpan(
                              style: TextStyle(fontFamily: 'Comic Sans MS', color: const Color(0xFFB49F7E), fontStyle: isUser ? FontStyle.italic : FontStyle.normal),
                              children: [
                                TextSpan(text: isUser ? 'YOU: ' : 'MUNCH: ', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFFF2D6A9))),
                                TextSpan(text: msg["text"]),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Chat Input ve Butonlar
                  Row(
                    children: [
                      GestureDetector(
                        onTap: _listen,
                        child: Container(
                          width: 45, height: 45,
                          decoration: BoxDecoration(
                            // Dinleme esnasında buton rengi değişecek
                            color: _isListening ? const Color(0xFFD42F2F) : const Color(0xFF1F110C),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(_isListening ? Icons.stop : Icons.mic, color: Colors.white, size: 22),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 15),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF5A1F07), Color(0xFF180903)]),
                            borderRadius: BorderRadius.circular(25),
                            boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.5), blurRadius: 10)],
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _chatController,
                                  style: const TextStyle(color: Color(0xFFD8C2B1)),
                                  decoration: const InputDecoration(
                                    hintText: 'Type your message here.',
                                    hintStyle: TextStyle(color: Color(0xFF8C7365)),
                                    border: InputBorder.none,
                                  ),
                                  onSubmitted: (_) => _sendMessage(),
                                ),
                              ),
                              GestureDetector(
                                onTap: _sendMessage,
                                child: Container(
                                  width: 35, height: 35,
                                  decoration: const BoxDecoration(color: Color(0xFF2A1610), shape: BoxShape.circle),
                                  child: const Icon(Icons.send, color: Colors.white, size: 18),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}