# SCNet

- Model and weights: [SCNet](https://github.com/starrytong/SCNet) (Weinan Tong et al., *SCNet: Sparse Compression Network for Music Source Separation*, 2024), copyright (c) 2024 starrytong, MIT. The author says the released weights are MIT too and may be passed on in other formats, with attribution: https://github.com/starrytong/SCNet/issues/35
- Core ML conversion: `SCNet_fp32.mlpackage` from https://huggingface.co/simopa71/preso-stems (MIT, no retraining), fetched 3 December 2026, bundled unchanged as `Sources/Resources/Models/SCNet.mlpackage`.
- SHA-256: `weight.bin` 19068667fcbdb502673e9b15a3887170303b4c5aac99550dc923ad11f794cd37, `model.mlmodel` 1a96b1efe357797abca675f0d854924a6056b7cc8785ebe4725febd9aae124d0.
- The spectrum, levels and cross-fade around it (`KaraokeSongVoice.swift`) are Lunalyr's own, after the conversion's model card.
- Trained by its authors on MUSDB18-HQ, a dataset for research and educational use.
