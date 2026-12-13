# Continuous Payload-Bearing DMT for Fiber-Optic ISAC

Reference MATLAB code and experimental data for our JLT paper “A Continuous Payload-Bearing Discrete Multitone Modulation Framework for Fiber-Optic Integrated Sensing and Communication.”

A continuous DMT waveform carries data and probes the fiber for distributed acoustic sensing (DAS). This example implements the cyclic-prefix DMT (CP-DMT) sensing method in [1] with different experimental parameters. Both recordings capture a 600 Hz vibration near the far end of a 5.2 km fiber.

If you use the code or data, please cite [all three papers](#references-and-bibtex). If you have any questions, please contact [hhuang1799@gmail.com](mailto:hhuang1799@gmail.com).

## Run the DAS example

Tested with **MATLAB R2025a** and **Signal Processing Toolbox**. Download both ZIP files from [Release v1.0.0](https://github.com/huanhuan1799/Continuous-Payload-Bearing-DMT-for-Fiber-Optic-ISAC/releases/tag/v1.0.0) and extract the two raw CSV recordings.

1. Place the two CSV files beside [`DMT_DAS_CP_RX_LOAOM_AWGBPDR1.m`](DMT_DAS_CP_RX_LOAOM_AWGBPDR1.m). Keep the [reference MAT file](DMT_ISAC_CP_TX_R1_output/DMT_ISAC_CP_TX_R1_5200m_213blk_256MHzBW_0MHzIF_1600MSa_receiver_reference.mat) in `DMT_ISAC_CP_TX_R1_output/`.
2. Set the MATLAB Current Folder to the script directory and run the script for recording 1.
3. For recording 2, change the filename suffix in `inputCsvFile` from `_1.csv` to `_2.csv` and rerun the script.

Each run yields 270 valid frames. The fitted vibration frequencies are 599.94 Hz for recording 1 and 600.11 Hz for recording 2.

## License

The MATLAB code, reference MAT file, and experimental data are for **noncommercial use only**. See [LICENSE](LICENSE).

## References and BibTeX

[1] H. Huang, Z. Chen, Z. Xue, D. Zou, and Y. Cai, “A Continuous Payload-Bearing Discrete Multitone Modulation Framework for Fiber-Optic Integrated Sensing and Communication,” Accepted, *J. Lightwave Technol.*, Dec. 2026. [arXiv:2608.29020v2](https://arxiv.org/abs/2608.29020v2)

In [1], we extend the shared-waveform approach of [2] to continuous DMT with or without a cyclic prefix. Data transmission continues while the receiver collects Rayleigh backscatter.

[2] H. Huang, Z. Xue, Z. Chen, Z. Tian, D. Zou, G. Shen, and Y. Cai, “Cyclic-Prefix OFDM Probing for Spatial-ISI-Free Distributed Acoustic Sensing via Frequency-Domain Channel Reconstruction,” Accepted, *J. Lightwave Technol.*, Nov. 2026. [arXiv:2606.19724v2](https://arxiv.org/abs/2606.19724v2)

To our knowledge, [2] was the first to model distributed Rayleigh backscatter in optical fiber as a finite-memory multipath channel for spatial-ISI-free DAS. In that work, we proposed and demonstrated a fiber-optic ISAC scheme that uses a single CP-OFDM waveform for both forward communication and DAS.

[3] Z. Chen, Z. Xue, H. Huang, Y. Jiang, D. Zou, G. Shen, and Y. Cai, “Fading Suppression in Distributed Acoustic Sensing Using Frequency-Domain Replica Reconstruction and Noise-Whitened Principal Component Combining,” 2026. [arXiv:2610.34224](https://arxiv.org/abs/2610.34224)

The receivers in [1] and [2] use the frequency-diversity method described in [3] to suppress Rayleigh fading. It combines a full-band response with overlapping subband responses after noise whitening.

<details>
<summary>Copy BibTeX for all three papers</summary>

```bibtex
@article{huang2026continuousdmt,
  author  = {Huan Huang and Ziang Chen and Zhiyang Xue and Dongdong Zou and Yi Cai},
  title   = {A Continuous Payload-Bearing Discrete Multitone Modulation Framework for Fiber-Optic Integrated Sensing and Communication},
  journal = {Journal of Lightwave Technology},
  year    = {2026},
  note    = {Accepted for publication in December 2026},
  url     = {https://arxiv.org/abs/2608.29020v2}
}

@article{huang2026cpofdm,
  author  = {Huan Huang and Zhiyang Xue and Ziang Chen and Zhongxing Tian and Dongdong Zou and Gangxiang Shen and Yi Cai},
  title   = {Cyclic-Prefix {OFDM} Probing for Spatial-{ISI}-Free Distributed Acoustic Sensing via Frequency-Domain Channel Reconstruction},
  journal = {Journal of Lightwave Technology},
  year    = {2026},
  note    = {Accepted for publication in November 2026},
  url     = {https://arxiv.org/abs/2606.19724v2}
}

@misc{chen2026fading,
  author       = {Ziang Chen and Zhiyang Xue and Huan Huang and Yuhan Jiang and Dongdong Zou and Gangxiang Shen and Yi Cai},
  title        = {Fading Suppression in Distributed Acoustic Sensing Using Frequency-Domain Replica Reconstruction and Noise-Whitened Principal Component Combining},
  howpublished = {arXiv:2610.34224},
  year         = {2026},
  url          = {https://arxiv.org/abs/2610.34224}
}
```

</details>
