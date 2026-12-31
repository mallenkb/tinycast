# Third-party code and data

## Code copied into this repository

`src/metal_bridge.h`, `src/metal_bridge.m`, and `src/metal.blood` are copied from llama.blood, with
the `bc_` prefix renamed to `wb_` and one function (`wb_buffer_copy`) added. The structure of
`src/kernels/matmul_enc.metal`, `gate0/kernel_run.blood`, `gate0/main.blood`, `tests/verify.sh`,
`tests/py.sh`, and `bench/run_bench.py` also follows llama.blood.

llama.blood: MIT License, Copyright (c) 2026 Hemant.

llama.blood's Metal bridge follows the design of blood-metal's Objective-C shim: MIT License,
Copyright (c) 2026 blood-metal contributors.

## Models, formats, and algorithms

- OpenAI Whisper: MIT License, Copyright (c) 2022 OpenAI. The model architecture, the
  log-mel spectrogram, the token rules, and the window seek rule come from OpenAI's code. The
  reference scripts in `tests/` and `gate0/` run the `openai-whisper` package itself. The model
  weights are OpenAI's.
- whisper.cpp: MIT License, Copyright (c) 2023-2026 The ggml authors. whisper.blood reads the
  `ggml-*.bin` model files that whisper.cpp publishes, unmodified. `audio/jfk.wav` is
  whisper.cpp's sample file. whisper.cpp v1.9.6 is the benchmark baseline. None of its code is
  in this repository.
- FUTO ACFT Whisper weights, by FUTO: Apache License 2.0, as stated on the model cards of
  <https://huggingface.co/futo-org/acft-whisper-base.en> and
  <https://huggingface.co/futo-org/acft-whisper-small.en>. They are fine-tuned from OpenAI Whisper to
  accept a shorter audio context, which `--trim` needs. `tests/acft2ggml.py` converts them to the
  `ggml-*.bin` format (it copies the weights into a stock file, as FP16 where that file uses FP16).
  The training code, <https://github.com/futo-org/whisper-acft>, is under the MIT License. Neither
  the weights nor FUTO's code is in this repository.

## Data

- LibriSpeech ASR corpus, test-clean: CC BY 4.0, by Vassil Panayotov, Guoguo Chen, Daniel Povey,
  and Sanjeev Khudanpur, <https://www.openslr.org/12>. `tests/get_data.sh` downloads it and
  `tests/build_audio.py` joins utterances of five speakers into the test files. The audio is
  not stored in this repository.

## The MIT License text

The three MIT licenses above use this text, each with its own copyright line:

```text
Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
