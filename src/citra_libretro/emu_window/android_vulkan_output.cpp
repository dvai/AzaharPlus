// Copyright 2026 SaveDeck contributors. GPL-3.0-or-later.
#include "citra_libretro/emu_window/android_vulkan_output.h"

#include <android/api-level.h>
#include <android/hardware_buffer.h>
#include <android/native_window.h>
#include <media/NdkImageReader.h>
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <GLES2/gl2ext.h>
#include <dlfcn.h>
#include <cerrno>
#include <fcntl.h>
#include <unistd.h>
#include <string>

#include <adrenotools/driver.h>
#include "citra_libretro/environment.h"
#include "common/dynamic_library.h"
#include "jni/driver_probe.h"

namespace {
template <typename T>
T EglProc(const char* name) {
    return reinterpret_cast<T>(eglGetProcAddress(name));
}

const auto GetBuffer = EglProc<PFNEGLGETNATIVECLIENTBUFFERANDROIDPROC>("eglGetNativeClientBufferANDROID");
const auto CreateImage = EglProc<PFNEGLCREATEIMAGEKHRPROC>("eglCreateImageKHR");
const auto DestroyImage = EglProc<PFNEGLDESTROYIMAGEKHRPROC>("eglDestroyImageKHR");
const auto BindImage = EglProc<PFNGLEGLIMAGETARGETTEXTURE2DOESPROC>("glEGLImageTargetTexture2DOES");

void* OpenTurnip() {
    if (android_get_device_api_level() < 30) return nullptr;
    const auto* renderer = reinterpret_cast<const char*>(glGetString(GL_RENDERER));
    if (!renderer || std::string_view(renderer).find("Adreno") == std::string_view::npos)
        return nullptr;

    Dl_info info{};
    if (!dladdr(reinterpret_cast<void*>(&OpenTurnip), &info) || !info.dli_fname) return nullptr;
    const std::string path = info.dli_fname;
    if (path.empty() || path.front() != '/' || path.find('!') != std::string::npos)
        return nullptr;
    const std::string dir = path.substr(0, path.rfind('/') + 1) + "rf-turnip-v53/";
    return adrenotools_open_libvulkan(RTLD_NOW, ADRENOTOOLS_DRIVER_CUSTOM, nullptr,
        dir.c_str(), dir.c_str(), "libvulkan_freedreno.so", nullptr, nullptr);
}

std::shared_ptr<Common::DynamicLibrary> LoadDriver(bool turnip) {
    void* handle = turnip ? OpenTurnip() : dlopen("libvulkan.so", RTLD_NOW | RTLD_LOCAL);
    if (!handle) return {};
    std::string description;
    if (!ProbeTurnipDriver(handle, description, turnip)) {
        dlclose(handle);
        return {};
    }
    return std::make_shared<Common::DynamicLibrary>(handle);
}
} // namespace

AndroidVulkanOutput::~AndroidVulkanOutput() {
    // AImageReader owns its ANativeWindow. The RF renderer is shut down first.
    if (reader) AImageReader_delete(reader);
    if (!starting.empty()) unlink(starting.c_str());
}

bool AndroidVulkanOutput::Initialize(int width, int height) {
    if (!GetBuffer || !CreateImage || !DestroyImage || !BindImage ||
        eglGetCurrentContext() == EGL_NO_CONTEXT) return false;
    // A native crash during driver initialization cannot be caught by the
    // frontend. Give the next launch a chance to change the saved settings.
    const std::string directory = LibRetro::GetSaveDir();
    if (directory.empty()) return false;
    starting = directory + "/.savedeck-rf-vulkan-start";
    int marker = open(starting.c_str(), O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0600);
    if (marker < 0) {
        if (errno != EEXIST) starting.clear();
        return false;
    }
    close(marker);
    if (LibRetro::FetchVariable("citra_vulkan_driver", "system") == "turnip") {
        driver = LoadDriver(true);
        if (!driver) LibRetro::DisplayMessage("Turnip unavailable. Trying system Vulkan.");
    }
    if (!driver) driver = LoadDriver(false);
    if (!driver) return false;

    // Use an RGBA color attachment that can be imported as a normal GLES texture.
    return AImageReader_newWithUsage(width, height, AIMAGE_FORMAT_RGBA_8888,
        AHARDWAREBUFFER_USAGE_GPU_SAMPLED_IMAGE,
        3, &reader) == AMEDIA_OK && AImageReader_getWindow(reader, &window) == AMEDIA_OK && window;
}

bool AndroidVulkanOutput::Present(unsigned framebuffer, int width, int height) {
    AImage* image{};
    if (AImageReader_acquireLatestImage(reader, &image) != AMEDIA_OK || !image)
        return false; // The previous frame remains valid while Vulkan is rendering.
    std::unique_ptr<AImage, decltype(&AImage_delete)> release(image, AImage_delete);
    AHardwareBuffer* buffer{};
    if (AImage_getHardwareBuffer(image, &buffer) != AMEDIA_OK || !buffer) return false;
    AHardwareBuffer_Desc desc{};
    AHardwareBuffer_describe(buffer, &desc);
    const auto display = eglGetCurrentDisplay();
    const EGLint attrs[] = {EGL_IMAGE_PRESERVED_KHR, EGL_TRUE, EGL_NONE};
    auto native = CreateImage(display, EGL_NO_CONTEXT, EGL_NATIVE_BUFFER_ANDROID,
                              GetBuffer(buffer), attrs);
    if (native == EGL_NO_IMAGE_KHR) {
        LibRetro::DisplayMessage("Cannot import Vulkan buffers. Select OpenGL and reopen the game.");
        LibRetro::Shutdown();
        return false;
    }

    GLint previous_texture{}, previous_read{}, previous_draw{};
    glGetIntegerv(GL_TEXTURE_BINDING_2D, &previous_texture);
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &previous_read);
    glGetIntegerv(GL_DRAW_FRAMEBUFFER_BINDING, &previous_draw);
    const bool scissor = glIsEnabled(GL_SCISSOR_TEST);
    GLuint texture{}, source{};
    glGenTextures(1, &texture);
    glBindTexture(GL_TEXTURE_2D, texture);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    BindImage(GL_TEXTURE_2D, native);
    glGenFramebuffers(1, &source);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, source);
    glFramebufferTexture2D(GL_READ_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, texture, 0);
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, framebuffer);
    const bool ready = glCheckFramebufferStatus(GL_READ_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE &&
                       glCheckFramebufferStatus(GL_DRAW_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
    if (ready) {
        glDisable(GL_SCISSOR_TEST);
        // Android buffers start at the top, SaveDeck's GL framebuffer at the bottom.
        glBlitFramebuffer(0, 0, desc.width, desc.height, 0, height, width, 0,
                          GL_COLOR_BUFFER_BIT, GL_NEAREST);
        if (scissor) glEnable(GL_SCISSOR_TEST);
        // Hand Android the GPU release fence so Vulkan cannot overwrite an
        // image that GL still reads. Fall back to a CPU wait on older drivers.
        static const auto create = EglProc<PFNEGLCREATESYNCKHRPROC>("eglCreateSyncKHR");
        static const auto destroy = EglProc<PFNEGLDESTROYSYNCKHRPROC>("eglDestroySyncKHR");
        static const auto dup_fd = EglProc<PFNEGLDUPNATIVEFENCEFDANDROIDPROC>(
            "eglDupNativeFenceFDANDROID");
        int fd = -1;
        if (create && destroy && dup_fd) {
            auto fence = create(display, EGL_SYNC_NATIVE_FENCE_ANDROID, nullptr);
            if (fence != EGL_NO_SYNC_KHR) {
                glFlush();
                fd = dup_fd(display, fence);
                destroy(display, fence);
            }
        }
        if (fd >= 0)
            AImage_deleteAsync(release.release(), fd);
        else
            glFinish();
    }
    glBindFramebuffer(GL_DRAW_FRAMEBUFFER, previous_draw);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, previous_read);
    glBindTexture(GL_TEXTURE_2D, previous_texture);
    glDeleteFramebuffers(1, &source);
    glDeleteTextures(1, &texture);
    DestroyImage(display, native);
    if (ready && !starting.empty()) {
        unlink(starting.c_str());
        starting.clear();
    }
    if (!ready) {
        LibRetro::DisplayMessage("Cannot import Vulkan buffers. Select OpenGL and reopen the game.");
        LibRetro::Shutdown();
    }
    return ready;
}
