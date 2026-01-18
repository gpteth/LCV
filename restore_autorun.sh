#!/bin/bash

echo "=== 恢复 AutoRun 功能 ==="
echo ""
echo "⚠️  警告：此操作将恢复所有 _triggerAutoRun() 调用"
echo ""
read -p "确认继续？(y/N) " -n 1 -r
echo ""

if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "操作已取消"
    exit 1
fi

echo ""
echo "1. 备份当前文件..."
cp src/bond/BondCore.sol src/bond/BondCore.sol.backup
echo "   ✅ 已备份到 src/bond/BondCore.sol.backup"
echo ""

echo "2. 恢复 _triggerAutoRun() 调用..."

# 使用 sed 取消注释（macOS 兼容）
if [[ "$OSTYPE" == "darwin"* ]]; then
    # macOS
    sed -i '' 's|// _triggerAutoRun();  // 临时禁用|_triggerAutoRun();|g' src/bond/BondCore.sol
    sed -i '' 's|// _triggerAutoRun(); // 临时禁用|_triggerAutoRun();|g' src/bond/BondCore.sol
    sed -i '' 's|// _triggerAutoRun();|_triggerAutoRun();|g' src/bond/BondCore.sol
else
    # Linux
    sed -i 's|// _triggerAutoRun();  // 临时禁用|_triggerAutoRun();|g' src/bond/BondCore.sol
    sed -i 's|// _triggerAutoRun(); // 临时禁用|_triggerAutoRun();|g' src/bond/BondCore.sol
    sed -i 's|// _triggerAutoRun();|_triggerAutoRun();|g' src/bond/BondCore.sol
fi

echo "   ✅ 已恢复所有调用"
echo ""

echo "3. 验证恢复结果..."
active_count=$(grep "_triggerAutoRun();" src/bond/BondCore.sol | grep -v "//" | wc -l | tr -d ' ')
echo "   活跃调用数: $active_count"

if [ "$active_count" -gt 0 ]; then
    echo "   ✅ AutoRun 功能已恢复"
else
    echo "   ⚠️  未检测到活跃调用，请手动检查"
fi
echo ""

echo "4. 检查语法错误..."
forge build --force 2>&1 | grep -i "error" | head -5
if [ $? -eq 0 ]; then
    echo "   ⚠️  发现编译错误，请检查"
    echo "   可以使用备份文件恢复: cp src/bond/BondCore.sol.backup src/bond/BondCore.sol"
else
    echo "   ✅ 编译通过"
fi
echo ""

echo "=== 恢复完成 ==="
echo ""
echo "下一步："
echo "  1. 检查代码变更: git diff src/bond/BondCore.sol"
echo "  2. 运行测试: forge test"
echo "  3. 升级合约: forge script script/upgrade/UpgradeBondCoreOnly.s.sol --broadcast"
echo "  4. 验证功能: forge script script/test/VerifyAutoRunTriggers.s.sol"
echo ""
echo "如需回滚："
echo "  cp src/bond/BondCore.sol.backup src/bond/BondCore.sol"
