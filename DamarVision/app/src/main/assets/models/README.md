# Models

Put YOLO detection models exported to LiteRT / TensorFlow Lite here (`*.tflite`). Each one is listed
in the app's model picker when the app starts; no rebuild of the code is needed beyond repackaging
the APK. To add models without rebuilding at all, use the in-app import, which copies them into the
app's own storage.

## Labels

Class names are looked up, in order, from:

1. a sidecar file next to the model with the same name and a `.txt` extension
   (`yolo11n.tflite` -> `yolo11n.txt`), one class name per line;
2. Ultralytics metadata embedded in the model (`names: {0: person, 1: bicycle, ...}`);
3. otherwise classes are shown as `class 0`, `class 1`, ...

## Exporting from Ultralytics

```bash
pip install ultralytics
yolo export model=yolo11n.pt format=tflite imgsz=320          # float32 + float16 files
yolo export model=yolo11n.pt format=tflite imgsz=320 int8=True  # full-integer quantized
```

Use `*_float16.tflite` for the GPU delegate and `*_int8.tflite` (or `*_full_integer_quant.tflite`) for
NNAPI / CPU. Supported output layouts are YOLOv8/YOLO11 (`[1, 4+C, N]`), YOLOv5 (`[1, N, 5+C]`) and
end-to-end NMS-free models such as YOLOv10/YOLO26 (`[1, N, 6]`).
