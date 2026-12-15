"""A spatial CNN baseline whose classifier size follows the frozen class map."""

import torch
from torch import nn

ARCHITECTURE_VERSION = "spatial-cnn-v1"


class HanziCNN(nn.Module):
    def __init__(self, num_classes: int):
        super().__init__()
        if isinstance(num_classes, bool) or not isinstance(num_classes, int) or num_classes < 2:
            raise ValueError("num_classes must be an integer >= 2")
        self.num_classes = num_classes
        self.features = nn.Sequential(
            nn.Conv2d(1, 32, 3, padding=1), nn.ReLU(), nn.MaxPool2d(2),
            nn.Conv2d(32, 64, 3, padding=1), nn.ReLU(), nn.MaxPool2d(2),
            nn.Conv2d(64, 128, 3, padding=1), nn.ReLU(),
            # Retain coarse spatial structure; benchmark against the older 1x1 proposal.
            nn.AdaptiveAvgPool2d((4, 4)),
        )
        self.classifier = nn.Sequential(
            nn.Flatten(), nn.Linear(128 * 4 * 4, 256), nn.ReLU(),
            nn.Dropout(0.2), nn.Linear(256, num_classes),
        )

    def forward(self, images: torch.Tensor) -> torch.Tensor:
        return self.classifier(self.features(images))


class CenterShiftEnsemble(nn.Module):
    """Average the centered input and four small shifts inside the ink padding."""

    def __init__(self, model: HanziCNN):
        super().__init__()
        self.model = model

    def forward(self, images: torch.Tensor) -> torch.Tensor:
        centered = self.model(images)
        shifted = sum(
            self.model(torch.roll(images, shift, dims=(-2, -1)))
            for shift in ((0, 2), (0, -2), (2, 0), (-2, 0))
        )
        return 0.5 * centered + 0.125 * shifted
