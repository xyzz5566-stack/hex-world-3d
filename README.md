# HexWorld3D

六角 3D 地形原型（Godot 4.3 / GL Compatibility）。走「砍掉扇形系統」的 B 路線，先用 3D 六角柱 + KayKit 森林素材驗證手感與視覺。

## 目前內容

- `scripts/hex_world.gd`：程序化六角地形（MultiMesh，一個 draw call 畫完整片）
- 六角柱網格是程式產生的，**沒有素材也能直接跑**（會出現彩色六角地圖）
- 點格子＝換地形（草→林→沙→水→岩），拖曳＝轉視角，滾輪＝縮放
- 放入 KayKit 素材後，森林／石地會自動長出樹木岩石

## KayKit 素材放法（重要）

```
assets/models/kaykit_forest_nature/
├─ gltf/        ← 整包 .gltf + .bin 丟這裡
└─ Textures/    ← 整包貼圖丟這裡，必須與 gltf 同層
```

`.gltf` 內用相對路徑 `../Textures/xxx.png` 引用貼圖，**兩個資料夾拆開就會變粉紅模型**。資料夾名稱大小寫要保留（`Textures` 大寫 T）。

放入後在 Godot 開一次專案讓它匯入，再按執行即可看到裝飾物。

## 部署

push `main` → GitHub Actions 自動匯出 Web → gh-pages。
