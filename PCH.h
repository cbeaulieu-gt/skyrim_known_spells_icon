#pragma once

#include "RE/Skyrim.h"
#include "SKSE/SKSE.h"

// Windows GDI defines GetObject as a macro, which renames RE::InventoryEntryData::GetObject.
#undef GetObject

#include <spdlog/sinks/basic_file_sink.h>

using namespace std::literals;
namespace logger = SKSE::log;
