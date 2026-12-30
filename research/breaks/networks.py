import json
import sys

import numpy as np
import torch
from torch.nn import functional as F
from torch.nn.modules.utils import consume_prefix_in_state_dict_if_present
import yaml

from speech import MODELS


def load(name):
    return torch.load(MODELS / name, map_location="cpu", weights_only=True, mmap=True)


def vocoder(root, config, weights, device):
    from hifigan.models import Generator
    if root.name == "knn-vc":
        from hifigan.utils import AttrDict
    else:
        from hifigan import AttrDict

    params = json.loads((root / "hifigan" / config).read_text())
    model = Generator(AttrDict(params))
    model.load_state_dict(load(weights)["generator"])
    model.eval()
    model.remove_weight_norm()
    return model.to(device)


class Wesper:
    def __init__(self, device):
        root = MODELS / "wesper-demo"
        sys.path[:0] = [str(root), str(root / "libs/FastSpeech2")]
        from libs.hubert.model import HubertSoft
        import model.modules
        import utils.tools
        from model import FastSpeech2

        self.device = model.modules.device = utils.tools.device = device
        self.encoder = HubertSoft()
        params = load("model-layer12-450000.pt")["hubert"]
        consume_prefix_in_state_dict_if_present(params, "module.")
        self.encoder.load_state_dict(params)
        self.encoder.eval().to(device)
        pre = yaml.safe_load((root / "config/my_preprocess16k_LJ.yaml").read_text())
        pre["path"]["preprocessed_path"] = str(root / pre["path"]["preprocessed_path"])
        cfg = yaml.safe_load((root / "config/my_model16000.yaml").read_text())
        self.decoder = FastSpeech2(pre, cfg)
        scalars = [np.core.multiarray.scalar, np.dtype, np.dtypes.Float64DType, np.dtypes.Float32DType]
        with torch.serialization.safe_globals(scalars):
            self.decoder.load_state_dict(load("lambda_best.tar")["model"])
        self.decoder.eval().to(device)
        self.vocoder = vocoder(root, "my_config_v1_16000.json", "g_00205000", device)

    @torch.inference_mode()
    def __call__(self, x):
        units = self.encoder.units(torch.from_numpy(x)[None, None].to(self.device))
        n = units.shape[1]
        lengths = torch.tensor([n], device=self.device)
        durations = torch.ones((1, n), dtype=torch.long, device=self.device)
        mel = self.decoder(None, units, lengths, n, d_targets=durations)[1]
        return self.vocoder(mel.transpose(1, 2))[0, 0].cpu().numpy()


class Neighbors:
    def __init__(self, device):
        root = MODELS / "knn-vc"
        sys.path.insert(0, str(root))
        from wavlm.WavLM import WavLM, WavLMConfig

        self.device = device
        state = load("WavLM-Large.pt")
        self.encoder = WavLM(WavLMConfig(state["cfg"]))
        self.encoder.load_state_dict(state["model"])
        self.encoder.eval().to(device)
        self.vocoder = vocoder(root, "config_v1_wavlm.json", "prematch_g_02500000.pt", device)

    def features(self, x):
        padded = F.pad(torch.from_numpy(x)[None].to(self.device), (40, 40))
        return self.encoder.extract_features(padded, output_layer=6)[0][0]

    @torch.inference_mode()
    def enroll(self, x):
        self.bank = self.features(x)
        self.keys = F.normalize(self.bank)

    @torch.inference_mode()
    def __call__(self, x):
        distances = F.normalize(self.features(x)) @ self.keys.T
        indices = distances.topk(4).indices
        matched = self.bank[indices].mean(dim=1)
        return self.vocoder(matched[None])[0, 0].cpu().numpy()
