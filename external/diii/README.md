DIII public API header (`DIII_API.h`) lives here.

Two upstream DIII sources are supported. Their `api/DIII_API.h` files are identical in API, so a single copy is used for both builds:

- Original: https://github.com/JerryYOJ/Dynamic-Inventory-Icon-Injector-SKSE
  pinned at https://github.com/JerryYOJ/Dynamic-Inventory-Icon-Injector-SKSE/commit/783444cbed8ff02ba4fa59e4c74d57d3d3f90daf
- Anpimi fork (Skyrim 1.7.104+): https://github.com/Anpimi/Dynamic-Inventory-Icon-Injector-SKSE
  pinned at https://github.com/Anpimi/Dynamic-Inventory-Icon-Injector-SKSE/commit/4054ab2fb1

- File: api/DIII_API.h
- Destination path in this project: external/diii/DIII_API.h

The plugin builds without this file, but DIII integration is disabled until the header is present.
