// Copyright 2026 SaveDeck contributors. GPL-3.0-or-later.
#pragma once

#include <memory>
#include <string>
struct AImageReader;
struct ANativeWindow;
namespace Common { class DynamicLibrary; }

// RF owns the Vulkan swapchain. SaveDeck owns the GLES presentation context.
class AndroidVulkanOutput final {
public:
    ~AndroidVulkanOutput();
    bool Initialize(int width, int height);
    bool Present(unsigned framebuffer, int width, int height);

    ANativeWindow* window{};
    std::shared_ptr<Common::DynamicLibrary> driver;
private:
    AImageReader* reader{};
    std::string starting;
};
