#!/bin/bash
# 合并后的构建脚本，支持APK和XAPK格式
# 公共变量参数 部分从Github Action中传入
BUILD_TOOLS_DIR=$(find ${ANDROID_HOME}/build-tools -maxdepth 1 -type d | sort -V | tail -n 1)
AAPT_PATH="${BUILD_TOOLS_DIR}/aapt"
DOWNLOAD_DIR="."
GAME_SERVER=$1
APK_URL=$2
BUILD_TYPE="APK" # 默认构建类型

# 检查参数
CHECK_PARAM() {
    if [ -z "${GAME_SERVER}" ]; then
        echo "服务器名称不能为空"
        exit 1
    fi

    if ! echo "${GAME_SERVER}" | grep -q "^[a-zA-Z0-9]*$"; then
        echo "服务器参数包含非英文数字字符,请重新输入"
        exit 1
    fi

    case "${GAME_SERVER}" in
        "TW" | "EN" | "JP" | "KR")
            BUILD_TYPE="XAPK"
            echo "检测到需要使用XAPK构建模式: ${GAME_SERVER}"
            ;;
        *)
            if [ -z "${APK_URL}" ]; then
                echo "APK下载链接不能为空"
                exit 1
            fi
            BUILD_TYPE="APK"
            echo "使用标准APK构建模式: ${GAME_SERVER}"
            ;;
    esac
}

# 设置包名和文件名（XAPK模式使用）
SET_BUNDLE_ID() {
    case "$GAME_SERVER" in
        "TW")
            GAME_BUNDLE_ID="com.hkmanjuu.azurlane.gp"
            ;;
        "EN")
            GAME_BUNDLE_ID="com.YoStarEN.AzurLane"
            ;;
        "JP")
            GAME_BUNDLE_ID="com.YoStarJP.AzurLane"
            ;;
        "KR")
            GAME_BUNDLE_ID="kr.txwy.and.blhx"
            ;;
    esac
    APK_FILENAME="${GAME_BUNDLE_ID}.apk"
    echo "已设置包名为: ${GAME_BUNDLE_ID}"
}

# 下载apkeep（XAPK模式使用）
DOWNLOAD_APKEEP() {
    local OWNER="EFForg"
    local REPO="apkeep"
    local LIB_PLATFORM="x86_64-unknown-linux-gnu"
    local FILENAME="apkeep"
    local FALLBACK_URL="https://github.com/${OWNER}/${REPO}/releases/latest/download/apkeep-${LIB_PLATFORM}"

    echo "正在下载apkeep工具..."
    local API_RESPONSE=$(curl -s "https://api.github.com/repos/${OWNER}/${REPO}/releases/latest")
    local DOWNLOAD_LINK=$(echo "${API_RESPONSE}" | jq -r ".assets[]? | select(.name | contains(\"${LIB_PLATFORM}\")) | .browser_download_url" | head -n 1)

    if [ -z "${DOWNLOAD_LINK}" ] || [ "${DOWNLOAD_LINK}" == "null" ]; then
        echo "警告: API 获取 Apkeep 下载链接失败，使用备用直链..."
        DOWNLOAD_LINK="${FALLBACK_URL}"
    fi

    curl -L -f -o "${DOWNLOAD_DIR}/${FILENAME}" "${DOWNLOAD_LINK}"
    if [ $? -eq 0 ]; then
        echo "Apkeep下载成功！文件保存至：${DOWNLOAD_DIR}/${FILENAME}"
        chmod +x "${DOWNLOAD_DIR}/${FILENAME}"
    else
        echo "Apkeep下载失败，请重试"
        exit 1
    fi
}

# 下载ApkTool
DOWNLOAD_APKTOOL() {
    local OWNER="iBotPeaches"
    local REPO="Apktool"
    local FILENAME="apktool.jar"
    local FALLBACK_URL=""

    echo "正在下载Apktool..."
    if [ "${GAME_SERVER}" == "TW" ]; then
        API_URL="https://api.github.com/repos/${OWNER}/${REPO}/releases/tags/v2.12.1"
        FALLBACK_URL="https://github.com/${OWNER}/${REPO}/releases/download/v2.12.1/apktool_2.12.1.jar"
    else
        API_URL="https://api.github.com/repos/${OWNER}/${REPO}/releases/latest"
        FALLBACK_URL="https://github.com/${OWNER}/${REPO}/releases/download/v3.0.3/apktool_3.0.3.jar"
    fi
    
    local API_RESPONSE=$(curl -s "${API_URL}")
    local DOWNLOAD_LINK=$(echo "${API_RESPONSE}" | jq -r '.assets[]? | select(.name | endswith(".jar")) | .browser_download_url' | head -n 1)
    if [ -z "${DOWNLOAD_LINK}" ] || [ "${DOWNLOAD_LINK}" == "null" ]; then
        echo "警告: API 获取 Apktool 下载链接失败，使用备用直链..."
        DOWNLOAD_LINK="${FALLBACK_URL}"
    fi

    curl -L -f -o "${DOWNLOAD_DIR}/${FILENAME}" "${DOWNLOAD_LINK}"
    if [ $? -eq 0 ]; then
        echo "Apktool下载成功！文件保存至：${DOWNLOAD_DIR}/${FILENAME}"
    else
        echo "Apktool下载失败，请重试"
        exit 1
    fi
}

# 从本仓库 AL_Mod_Maker 目录反编译 MOD APK 并提取补丁文件
DOWNLOAD_MOD_MENU() {
    local MOD_APK_DIR="${DOWNLOAD_DIR}/AL_Mod_Maker"

    echo "正在查找 MOD APK 文件..."
    local MOD_APK=$(find "${MOD_APK_DIR}" -name "*.apk" -type f | head -1)

    if [ -z "${MOD_APK}" ]; then
        echo "错误: 未找到 MOD APK 文件！请确保 AL_Mod_Maker 目录下存在 APK 文件"
        exit 1
    fi

    echo "找到 MOD APK: ${MOD_APK}"

    local MOD_FILENAME=$(basename "${MOD_APK}")
    JMBQ_VERSION=$(echo "${MOD_FILENAME}" | grep -oP '\d+\.\d+\.\d+' | head -1)
    if [ -z "${JMBQ_VERSION}" ]; then
        JMBQ_VERSION="unknown"
    fi
    echo "MOD 版本: ${JMBQ_VERSION}"

    echo "正在反编译 MOD APK..."
    java -jar "${DOWNLOAD_DIR}/apktool.jar" d -f "${MOD_APK}" -o "${DOWNLOAD_DIR}/JMBQ"
    if [ $? -ne 0 ]; then
        echo "错误: MOD APK 反编译失败！"
        exit 1
    fi
    echo "MOD APK 反编译完成"

    # 保留 MOD 原本的多 dex 结构，仅将 smali 重命名为 smali_classes
    if [ -d "${DOWNLOAD_DIR}/JMBQ/smali" ] && [ ! -d "${DOWNLOAD_DIR}/JMBQ/smali_classes" ]; then
        mv "${DOWNLOAD_DIR}/JMBQ/smali" "${DOWNLOAD_DIR}/JMBQ/smali_classes"
    fi

    echo "JMBQ目录内容:"
    ls -la "${DOWNLOAD_DIR}/JMBQ" 2>/dev/null || echo "无法列出目录内容"

    # 确认 Main.smali 是否存在（包含 unknown 目录）
    local MAIN_SMALI=$(find "${DOWNLOAD_DIR}/JMBQ" -type f -name "Main.smali" | head -n 1)
    if [ -n "${MAIN_SMALI}" ]; then
        echo "已找到 Main.smali: ${MAIN_SMALI}"
    else
        echo "警告: 在 JMBQ 中未找到 Main.smali，请检查 AL_Mod_Maker APK 内容！"
    fi

    echo "JMBQ_VERSION=${JMBQ_VERSION}" >> "${GITHUB_ENV}"
}

# 下载APK（通用函数，根据构建类型执行不同的下载逻辑）
DOWNLOAD_APK() {
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        echo "正在使用apkeep下载XAPK..."
        "${DOWNLOAD_DIR}/apkeep" -a "${GAME_BUNDLE_ID}" "${DOWNLOAD_DIR}/"
        if [ $? -ne 0 ]; then
            echo "XAPK 下载失败！"
            exit 1
        fi
        echo "XAPK [${GAME_BUNDLE_ID}.xapk] 下载成功！"

        echo "当前目录内文件列表:"
        ls -la "${DOWNLOAD_DIR}"
        
        echo "正在从 XAPK 中提取文件..."
        unzip -o "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.xapk" -d "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}"
        if [ $? -ne 0 ]; then
            echo "错误: 解压失败！"
            exit 1
        fi
        mv "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}/${GAME_BUNDLE_ID}.apk" "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.apk"
    else
        APK_FILENAME="${GAME_SERVER}.apk"
        echo "正在下载APK..."
        curl -L -f -o "${DOWNLOAD_DIR}/${APK_FILENAME}" "${APK_URL}"
        if [ $? -ne 0 ]; then
            echo "APK下载失败"
            exit 1
        fi
        echo "APK [${APK_FILENAME}] 下载完成"
    fi
}

# 删除原始XAPK（XAPK模式使用）
DELETE_ORGINAL_XAPK() {
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        echo "删除原始XAPK文件..."
        rm -rf "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.xapk"
    fi
}

# 验证APK
VERIFY_APK() {
    local APK_TO_VERIFY
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        APK_TO_VERIFY="${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.apk"
    else
        APK_TO_VERIFY="${DOWNLOAD_DIR}/${GAME_SERVER}.apk"
    fi
    
    echo "正在验证APK: ${APK_TO_VERIFY}"
    [ ! -f "${APK_TO_VERIFY}" ] && { echo "APK文件未找到"; exit 1; }
    
    local FILE_SIZE=$(stat -f%z "${APK_TO_VERIFY}" 2>/dev/null || stat -c%s "${APK_TO_VERIFY}" 2>/dev/null)
    [ "${FILE_SIZE}" -lt 1024 ] && { echo "APK文件大小异常"; exit 1; }
    unzip -t "${APK_TO_VERIFY}" >/dev/null 2>&1 || { echo "APK文件损坏"; exit 1; }
    echo "APK验证通过"
}

# APK 解包
DECODE_APK() {
    local APK_TO_DECODE
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        APK_TO_DECODE="${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.apk"
    else
        APK_TO_DECODE="${DOWNLOAD_DIR}/${GAME_SERVER}.apk"
    fi
    
    echo "APK反编译: ${APK_TO_DECODE}"
    java -jar "${DOWNLOAD_DIR}/apktool.jar" d -f "${APK_TO_DECODE}" -o "${DOWNLOAD_DIR}/DECODE_Output"
    if [ $? -ne 0 ]; then
        echo "错误: APK 反编译失败！"
        exit 1
    fi
    echo "反编译完成。"
}

# 删除源APK
DELETE_ORGINAL_APK() {
    local APK_TO_DELETE
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        APK_TO_DELETE="${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.apk"
    else
        APK_TO_DELETE="${DOWNLOAD_DIR}/${GAME_SERVER}.apk"
    fi
    
    echo "删除原始APK文件..."
    rm -rf "${APK_TO_DELETE}"
}

# 合入MOD
PATCH_APK() {
    echo "正在合入MOD补丁..."
    cp -r "${DOWNLOAD_DIR}/JMBQ/assets/." "${DOWNLOAD_DIR}/DECODE_Output/assets/"
    if [ $? -ne 0 ]; then
        echo "错误: 复制资源文件失败！"
        exit 1
    fi
    echo "复制资源文件完成"

    local MAX_CLASS_NUM=$(find "${DOWNLOAD_DIR}/DECODE_Output/" -maxdepth 1 -type d -name "smali_classes*" 2>/dev/null | sed 's/.*smali_classes//' | sort -n | tail -1)
    if [ -z "${MAX_CLASS_NUM}" ]; then
        MAX_CLASS_NUM=1
    fi
    local NEW_CLASS_NUM=$((MAX_CLASS_NUM + 1))
    local FOUND_SRC=0

    # 1. 先处理 apktool 解出的 unknown 根目录散装 smali（Main.smali 通常在这里）
    local UNKNOWN_ROOT=""
    if [ -d "${DOWNLOAD_DIR}/JMBQ/unknown" ]; then
        UNKNOWN_ROOT="${DOWNLOAD_DIR}/JMBQ/unknown"
    elif [ -d "${DOWNLOAD_DIR}/JMBQ/com" ] || [ -d "${DOWNLOAD_DIR}/JMBQ/org" ] || [ -d "${DOWNLOAD_DIR}/JMBQ/kotlin" ]; then
        UNKNOWN_ROOT="${DOWNLOAD_DIR}/JMBQ"
    fi

    if [ -n "${UNKNOWN_ROOT}" ]; then
        for pkg in com kotlin org; do
            if [ -d "${UNKNOWN_ROOT}/${pkg}" ]; then
                FOUND_SRC=1
                local NEW_SMALI_DIR="smali_classes${NEW_CLASS_NUM}"
                echo "找到散装补丁目录: ${UNKNOWN_ROOT}/${pkg} -> 复制到 ${NEW_SMALI_DIR}"
                mkdir -p "${DOWNLOAD_DIR}/DECODE_Output/${NEW_SMALI_DIR}"
                cp -rf "${UNKNOWN_ROOT}/${pkg}" "${DOWNLOAD_DIR}/DECODE_Output/${NEW_SMALI_DIR}/" || {
                    echo "错误: 复制散装补丁 ${pkg} 失败！"
                    exit 1
                }
                NEW_CLASS_NUM=$((NEW_CLASS_NUM + 1))
            fi
        done
    fi

    # 2. 逐个复制 MOD 的各个 dex smali 目录到新的 smali_classesN，避免单 dex 超 64K
    for SRC_DIR in "${DOWNLOAD_DIR}/JMBQ"/smali_classes "${DOWNLOAD_DIR}/JMBQ"/smali_classes[0-9]*; do
        if [ -d "${SRC_DIR}" ]; then
            FOUND_SRC=1
            local NEW_SMALI_DIR="smali_classes${NEW_CLASS_NUM}"
            echo "找到MOD补丁目录: ${SRC_DIR} -> 将复制到 ${NEW_SMALI_DIR}"
            mkdir -p "${DOWNLOAD_DIR}/DECODE_Output/${NEW_SMALI_DIR}"
            cp -rf "${SRC_DIR}/." "${DOWNLOAD_DIR}/DECODE_Output/${NEW_SMALI_DIR}/" || {
                echo "错误: 复制 smali 文件失败！"
                exit 1
            }
            NEW_CLASS_NUM=$((NEW_CLASS_NUM + 1))
        fi
    done

    if [ "${FOUND_SRC}" -eq 0 ]; then
        echo "错误: MOD 补丁目录中未找到任何 smali 内容！"
        echo "JMBQ目录内容:"
        ls -la "${DOWNLOAD_DIR}/JMBQ" 2>/dev/null || echo "无法列出目录内容"
        exit 1
    fi
    echo "smali文件复制完成"

    local SMALI_FILE=$(find "${DOWNLOAD_DIR}/DECODE_Output" -type f -name "UnityPlayerActivity.smali")
    if [ -z "${SMALI_FILE}" ]; then
        echo "错误: UnityPlayerActivity.smali 文件未找到！"
        exit 1
    fi
    echo "已找到 UnityPlayerActivity.smali 文件，路径为: ${SMALI_FILE}"

    local LINE_NUM=$(grep -n ".method public constructor <init>()V" "${SMALI_FILE}" | cut -d: -f1)
    [ -z "${LINE_NUM}" ] && {
        echo "未找到构造函数"
        exit 1
    }

    echo "正在修改 ${SMALI_FILE} 文件..."
    sed -i -e "/\.method public constructor <init>()V/,/\.end method/{" \
           -e "/\.locals 0/a\    invoke-static {}, Lcom/android/support/Main;->Start()V" \
           -e "}" "${SMALI_FILE}" || {
        echo "错误：添加smali代码失败，请检查文件路径、权限或文件内容格式。"
        exit 1
    }
    echo "smali代码添加成功！"

    echo "正在修改 AndroidManifest.xml 文件..."
    local MANIFEST_FILE="${DOWNLOAD_DIR}/DECODE_Output/AndroidManifest.xml"
    sed -i 's#</application>#    <service android:name="com.android.support.Launcher" android:enabled="true" android:exported="false" android:stopWithTask="true"/>\n    </application>\n    <uses-permission android:name="android.permission.SYSTEM_ALERT_WINDOW"/>#' "${MANIFEST_FILE}" || {
        echo "错误：修改 AndroidManifest.xml 文件失败，请检查文件路径、权限或文件内容格式。"
        exit 1
    }
    echo "修改成功！"
    echo "补丁完成。"
}

# 注入MT文件提供器
INJECT_MT_PROVIDER() {
    echo "正在注入 MTDataFilesProvider..."
    local TARGET_DIR="${DOWNLOAD_DIR}/DECODE_Output"
    local MANIFEST_FILE="${TARGET_DIR}/AndroidManifest.xml"
    
    if [ ! -f "${MANIFEST_FILE}" ]; then
        echo "错误：找不到 ${MANIFEST_FILE}，解包可能失败或路径不匹配！"
        return 1
    fi
    
    local CURRENT_PKG=""
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        CURRENT_PKG="${GAME_BUNDLE_ID}"
    else
        CURRENT_PKG=$(grep -oP 'package="\K[^"]+' "${MANIFEST_FILE}")
    fi

    if [ -z "${CURRENT_PKG}" ]; then
        echo "无法识别包名，取消注入"
        return 1
    fi
    echo "识别到目标包名: ${CURRENT_PKG}"

    mkdir -p "${TARGET_DIR}/smali"
    if [ ! -d "MTDataFilesProvider/bin" ]; then
        echo "未找到 MTDataFilesProvider/bin 目录，请检查路径"
        return 1
    fi
    
    if [ -d "${TARGET_DIR}/smali_classes2" ]; then
        cp -r "MTDataFilesProvider/bin" "${TARGET_DIR}/smali_classes2/"
        echo "Smali 文件成功拷贝至 smali_classes2 (规避 64K 限制)"
    else 
        cp -r "MTDataFilesProvider/bin" "${TARGET_DIR}/smali_classes3/"
        echo "Smali 文件成功拷贝至 smali_classes3 (规避 64K 限制)"
    fi
    
    if grep -q "MTDataFilesProvider" "${MANIFEST_FILE}"; then
        echo "已存在 MT 组件，跳过修改"
    else
        local PROVIDER_XML="<provider android:name=\"bin.mt.file.content.MTDataFilesProvider\" android:authorities=\"${CURRENT_PKG}.MTDataFilesProvider\" android:exported=\"true\" android:grantUriPermissions=\"true\" android:permission=\"android.permission.MANAGE_DOCUMENTS\"><intent-filter><action android:name=\"android.content.action.DOCUMENTS_PROVIDER\"/></intent-filter></provider>"
        local ACTIVITY_XML="<activity android:name=\"bin.mt.file.content.MTDataFilesWakeUpActivity\" android:exported=\"true\" android:excludeFromRecents=\"true\" android:theme=\"@android:style/Theme.Translucent.NoTitleBar\" />"
        
        sed -i "s|</application>|${PROVIDER_XML}${ACTIVITY_XML}</application>|g" "${MANIFEST_FILE}"
        echo "AndroidManifest.xml 注入完成"

        if grep -q "MTDataFilesProvider" "${MANIFEST_FILE}"; then
            echo "AndroidManifest.xml 注入成功！"
        else
            echo "AndroidManifest.xml 注入失败！"
            return 1
        fi
    fi
}

# 打包APK
BUILD_APK() {
    local OUTPUT_APK
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        OUTPUT_APK="${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.apk"
    else
        OUTPUT_APK="${DOWNLOAD_DIR}/${GAME_SERVER}.apk"
    fi
    
    echo "正在重新构建已打补丁的 APK 文件: ${OUTPUT_APK}"
    java -jar "${DOWNLOAD_DIR}/apktool.jar" b -f "${DOWNLOAD_DIR}/DECODE_Output" -o "${OUTPUT_APK}"
    if [ $? -ne 0 ]; then
        echo "错误: APK 构建失败！"
        exit 1
    fi
    echo "APK 构建成功"
}

# 优化并签名APK
OPTIMIZE_AND_SIGN_APK() {
    export PATH=${PATH}:${BUILD_TOOLS_DIR}
    local KEY_DIR="${DOWNLOAD_DIR}/key/"
    local PRIVATE_KEY="${KEY_DIR}testkey.pk8"
    local CERTIFICATE="${KEY_DIR}testkey.x509.pem"
    local INPUT_APK
    local UNSIGNED_APK
    local FINAL_APK
    
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        INPUT_APK="${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.apk"
        UNSIGNED_APK="${GAME_BUNDLE_ID}.unsigned.apk"
    else
        INPUT_APK="${DOWNLOAD_DIR}/${GAME_SERVER}.apk"
        UNSIGNED_APK="${GAME_SERVER}.unsigned.apk"
    fi
    
    local OUTPUT_APK="${DOWNLOAD_DIR}/${UNSIGNED_APK}"
    local FINAL_APK="${INPUT_APK}"

    if [ ! -f "${INPUT_APK}" ]; then
        echo "错误：找不到输入APK文件: ${INPUT_APK}"
        exit 1
    fi

    if [ ! -f "${PRIVATE_KEY}" ] || [ ! -f "${CERTIFICATE}" ]; then
        echo "错误：找不到签名密钥文件"
        echo "请确保以下文件存在："
        echo "  - ${PRIVATE_KEY}"
        echo "  - ${CERTIFICATE}"
        exit 1
    else
        echo "已找到签名密钥："
        echo "  - ${PRIVATE_KEY}"
        echo "  - ${CERTIFICATE}"
    fi

    echo "正在优化APK..."
    if zipalign -f 4 "${INPUT_APK}" "${OUTPUT_APK}"; then
        echo "优化成功"
        rm "${INPUT_APK}"

        echo "正在签名APK..."
        if apksigner sign --key "${PRIVATE_KEY}" --cert "${CERTIFICATE}" "${OUTPUT_APK}"; then
            echo "签名成功"
            mv "${OUTPUT_APK}" "${FINAL_APK}"
        else
            echo "签名失败"
            exit 1
        fi
    else
        echo "优化失败"
        exit 1
    fi
}

# 获取并传回游戏版本
GET_GAME_VERSION() {
    local APK_TO_CHECK
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        APK_TO_CHECK="${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.apk"
    else
        APK_TO_CHECK="${DOWNLOAD_DIR}/${GAME_SERVER}.apk"
    fi
    
    if [ -f "${APK_TO_CHECK}" ]; then
        if [ -f "${AAPT_PATH}" ]; then
            GAME_VERSION=$("${AAPT_PATH}" dump badging "${APK_TO_CHECK}" | grep "versionName" | sed "s/.*versionName='\([^']*\)'.*/\1/" | head -1)
            if [ -z "${GAME_VERSION}" ] || [ "${GAME_VERSION}" = "''" ]; then
                GAME_VERSION="未知"
                echo "警告：无法从APK提取版本信息"
            fi
        else
            echo "错误：找不到aapt工具: ${AAPT_PATH}"
        fi
    else
        echo "错误：APK文件不存在: ${APK_TO_CHECK}"
    fi
    echo "VERSION=${GAME_VERSION}" >> "${GITHUB_ENV}"
    echo "游戏版本: ${GAME_VERSION}"
}

# 重命名APK（APK模式使用）
RENAME_APK() {
    if [ "${BUILD_TYPE}" = "APK" ] && [ -f "${DOWNLOAD_DIR}/${GAME_SERVER}.apk" ]; then
        if [ -f "${AAPT_PATH}" ]; then
            PACKAGE_NAME=$("${AAPT_PATH}" dump badging "${DOWNLOAD_DIR}/${GAME_SERVER}.apk" | grep "package: name=" | cut -d"'" -f2 | head -1)
            if [ -z "${PACKAGE_NAME}" ] || [ "${PACKAGE_NAME}" = "''" ]; then
                PACKAGE_NAME="${GAME_SERVER}"
                echo "警告：无法从APK提取包名，使用服务器名称作为包名"
            fi
            mv "${DOWNLOAD_DIR}/${GAME_SERVER}.apk" "${DOWNLOAD_DIR}/${PACKAGE_NAME}.apk"
            echo "重命名成功 [${PACKAGE_NAME}.apk]"
        else
            echo "错误：找不到aapt工具: ${AAPT_PATH}"
        fi
    fi
}

# 移动修改后的APK到源目录并重新打包XAPK（XAPK模式使用）
REPACK_XAPK() {
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        echo "正在重新打包XAPK..."
        mkdir -p "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}"
        mv -f "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.apk" "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}/${GAME_BUNDLE_ID}.apk"
        cd "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}" && zip -r "${GAME_BUNDLE_ID}.xapk" *
        cd - > /dev/null
        mv "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}/${GAME_BUNDLE_ID}.xapk" "${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.xapk"
        echo "XAPK重新打包完成"
    fi
}

# 生成7z分卷压缩包
CREATE_SPLIT_ARCHIVES() {
    local FINAL_FILE
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        FINAL_FILE="${DOWNLOAD_DIR}/${GAME_BUNDLE_ID}.xapk"
    else
        if [ -f "${DOWNLOAD_DIR}/${PACKAGE_NAME}.apk" ]; then
            FINAL_FILE="${DOWNLOAD_DIR}/${PACKAGE_NAME}.apk"
        else
            FINAL_FILE="${DOWNLOAD_DIR}/${GAME_SERVER}.apk"
        fi
    fi
    
    if [ ! -f "${FINAL_FILE}" ]; then
        echo "错误: 最终文件未找到: ${FINAL_FILE}"
        exit 1
    fi
    echo "正在压缩 ${FINAL_FILE}"
    7z a -v800M "${GAME_SERVER}-V.${GAME_VERSION}.7z" "${FINAL_FILE}" || {
        echo "错误: 7z 压缩失败！"
        exit 1
    }
    echo "分卷压缩完成: ${GAME_SERVER}-V.${GAME_VERSION}.7z"
}

# 打印Logo
PRINT_LOGO() {
    cat << "EOF"

 ________  ________  ___  ___  ________  ___       ________  ________   _______              ___  _____ ______   ________  ________      
|\   __  \|\_____  \|\  \|\  \|\   __  \|\  \     |\   __  \|\   ___  \|\  ___ \            |\  \|\   _ \  _   \|\   __  \|\   __  \     
\ \  \|\  \\___/  /\ \  \\  \ \  \|\  \ \  \    \ \  \|\  \ \  \\ \  \ \   __/|           \ \  \ \  \\__\ \  \ \  \|\ /\ \  \|\  \    
 \ \   __  \   /  / /\ \  \\  \ \   _  _\ \  \    \ \   __  \ \  \\ \  \ \  \_|/__       __ \ \  \ \  \\|__| \  \ \   __  \ \  \\  \\  
  \ \  \ \  \ /  /_/__\ \  \\  \ \  \\  \\ \  \____\ \  \ \  \ \  \\ \  \ \  \_|\ \     |\  \\\_\  \ \  \    \ \  \ \  \|\  \ \  \\  \\  
   \ \__\ \__\\________\ \_______\ \__\\ _\\ \_______\ \__\ \__\ \__\\ \__\ \_______\    \ \________\ \__\    \ \__\ \_______\ \_____  \ 
    \|__|\|__\|\|_______|\|_______|\|__|\|__\|_______|\|__|\|__|\|__| \|__\|_______|     \|________|\|__|     \|__\|_______|\|___| \__\
                                                                                                                                    \|__|
                                                                                                                                         
                                                                                                                                                                                                 
EOF
}

# 主执行函数
main() {
    PRINT_LOGO
    CHECK_PARAM
    
    if [ "${BUILD_TYPE}" = "XAPK" ]; then
        SET_BUNDLE_ID
        DOWNLOAD_APKEEP
        DOWNLOAD_APKTOOL
        DOWNLOAD_MOD_MENU
        DOWNLOAD_APK
        DELETE_ORGINAL_XAPK
        VERIFY_APK
        DECODE_APK
        DELETE_ORGINAL_APK
        PATCH_APK
        INJECT_MT_PROVIDER
        BUILD_APK
        OPTIMIZE_AND_SIGN_APK
        GET_GAME_VERSION
        REPACK_XAPK
    else
        DOWNLOAD_APKTOOL
        DOWNLOAD_MOD_MENU
        DOWNLOAD_APK
        VERIFY_APK
        DECODE_APK
        DELETE_ORGINAL_APK
        PATCH_APK
        INJECT_MT_PROVIDER
        BUILD_APK
        OPTIMIZE_AND_SIGN_APK
        GET_GAME_VERSION
        RENAME_APK
    fi
    
    CREATE_SPLIT_ARCHIVES
    echo "构建完成！构建类型: ${BUILD_TYPE}"
}

# 执行主函数
main
