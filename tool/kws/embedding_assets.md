# Part 6C.1E | Artifact inspection

27 December 2026. No inference. All numbers in bytes. Run `python tool/kws/inspect_encoder.py` to repeat static inspection. This reads only the pinned model over HTTPS, verifies its SHA-256, then reads graph metadata in memory. Python 3.11.9 and requests 2.34.2. No framework installed. No private inputs.

| Publisher asset | Evidence | Result |
|---|---|---|
| [Harvard Edge v0.1-alpha](https://github.com/harvard-edge/multilingual_kws/releases/tag/v0.1-alpha) | GitHub release API, linked from [tutorial](https://github.com/harvard-edge/multilingual_kws/blob/main/multilingual_kws_intro_tutorial.ipynb) | multilingual_context_73_0.8011.tar.gz 82,948,929. Keras load_model directory, dense_2. No GitHub license or asset digest returned. No archive downloaded |
| [openWakeWord v0.5.1](https://github.com/dscripka/openWakeWord/releases/tag/v0.5.1) | GitHub release metadata | embedding_model.onnx 1,326,578 plus melspectrogram.onnx 1,087,958. TFLite equivalents 1,330,312 and 1,092,516. No release hashes returned. No weights downloaded |
| [Xenova/whisper-tiny](https://huggingface.co/Xenova/whisper-tiny/blob/5332fcc35e32a33b86612b9a57a89be7906102b1/onnx/encoder_model_quantized.onnx) | Model metadata and verified HTTP 200 body | 10,124,910. SHA-256 fd9d995b9dcb0520f0dbf6cf68651af639fc385f594d9d876e69ca2802dc438e |

Xenova revision 5332fcc35e32a33b86612b9a57a89be7906102b1. config.json confirms 80 Mel bins, width 384 and 1,500 source positions. preprocessor_config.json specifies 16 kHz, FFT 400, hop 160, 30 s. generation_config.json includes Tagalog token 50348. That token belongs to the decoder and does not condition this encoder.

ONNX opset 11. Float input_features with symbolic batch, feature and time axes. Float last_hidden_state at half temporal resolution × 384. Four additional encoder_attentions outputs, each [batch,6,1500,1500] float. For batch one these represent 216,000,000 bytes together if materialized. Requesting only hidden states may save output storage. Internal attention still has a cost. Symbolic axes do not establish safe short inputs.

Observed operator counts
```
Constant 128   Mul 81   Unsqueeze 68   Add 55   Reshape 42
Concat 40   Cast 26   MatMulInteger 24   Transpose 21
DynamicQuantizeLinear 18   ReduceMean 18   Div 15   Shape 12
Gather 12   Sub 9   Pow 9   Sqrt 9   MatMul 8   Erf 6   Softmax 4   ConvInteger 2
```

[ONNX Runtime Android 1.22.0 AAR](https://repo.maven.apache.org/maven2/com/microsoft/onnxruntime/onnxruntime-android/1.22.0/onnxruntime-android-1.22.0.aar). Maven range GET of final 65,536 bytes returned 206 and total 28,515,295. ZIP central directory, libonnxruntime.so plus libonnxruntime4j_jni.so. Exclude x86 for the previous three-ABI build.

| ABI | Uncompressed pair | Compressed pair in AAR |
|---|---:|---:|
| arm64-v8a | 18,314,824 | 6,589,795 |
| armeabi-v7a | 13,316,012 | 6,024,909 |
| x86_64 | 21,970,744 | 7,832,436 |

classes.jar is 110,932 before dexing. APK packaging and ABI splits will change these figures.
