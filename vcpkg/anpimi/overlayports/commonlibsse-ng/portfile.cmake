vcpkg_from_github(
        OUT_SOURCE_PATH SOURCE_PATH
        REPO alandtse/CommonLibSSE-NG
        REF 8c12f8228d39bc4858efcda1f1b4b81f69f32904
        SHA512 1032f63ea77cc3d6468d403c70fb227e8b993fd71c6a9a7616c3806f344ea50dabc24895a9d8ea00bc02ef69b8ab594ed20330d37500dd0263b9227cf2ca5508
        HEAD_REF ng
)

# CommonLib's trampoline checks use the hde64 sources from MinHook.
vcpkg_from_github(
        OUT_SOURCE_PATH HDE64_SOURCE_PATH
        REPO TsudaKageyu/minhook
        REF v1.3.4
        SHA512 8a33233598b56ad9da44d22d470c2432f68364dac31bc719fcd6b085e681fa10ddd41865fbde056ee7f4e7a075cc135344b6bf444eadbd7e7314ee1bedfd89b5
        HEAD_REF master
)

vcpkg_configure_cmake(
        SOURCE_PATH "${SOURCE_PATH}"
        PREFER_NINJA
        OPTIONS -DBUILD_TESTS=off -DSKSE_SUPPORT_XBYAK=on -DENABLE_SKYRIM_VR=off
                "-DFETCHCONTENT_SOURCE_DIR_HDE64=${HDE64_SOURCE_PATH}"
)

vcpkg_install_cmake()
vcpkg_cmake_config_fixup(PACKAGE_NAME CommonLibSSE CONFIG_PATH lib/cmake/CommonLibSSE)
vcpkg_copy_pdbs()

file(REMOVE_RECURSE "${CURRENT_PACKAGES_DIR}/debug/include")

vcpkg_install_copyright(FILE_LIST
        "${SOURCE_PATH}/COPYING.txt"
        "${SOURCE_PATH}/EXCEPTIONS.md"
        "${SOURCE_PATH}/licenses/LICENSE-MIT.txt"
        "${SOURCE_PATH}/licenses/LICENSE-hde64.txt")
