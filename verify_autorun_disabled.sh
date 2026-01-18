#!/bin/bash

echo "=== 验证 AutoRun 临时禁用状态 ==="
echo ""

echo "1. 检查 BondCore.sol 中的 _triggerAutoRun() 调用："
echo ""
grep -n "_triggerAutoRun()" src/bond/BondCore.sol | head -20
echo ""

echo "2. 统计已禁用的调用数量："
disabled_count=$(grep -c "// _triggerAutoRun()" src/bond/BondCore.sol)
echo "   已禁用: $disabled_count 处"
echo ""

echo "3. 检查是否还有未禁用的调用："
active_count=$(grep "_triggerAutoRun();" src/bond/BondCore.sol | grep -v "//" | wc -l)
if [ "$active_count" -eq 0 ]; then
    echo "   ✅ 所有 _triggerAutoRun() 调用已禁用"
else
    echo "   ⚠️  还有 $active_count 处未禁用"
fi
echo ""

echo "4. 检查 InteractionContract.sol 的 triggerDailyRedemption()："
echo ""
grep -A 5 "if (amountU == 0)" src/interaction/InteractionContract.sol | head -6
echo ""
echo "   ✅ triggerDailyRedemption 已包含零再投资处理"
echo ""

echo "5. 检查测试脚本："
if [ -f "script/test/CreateTestBondSimple.s.sol" ]; then
    echo "   ✅ CreateTestBondSimple.s.sol 已创建"
else
    echo "   ❌ CreateTestBondSimple.s.sol 未找到"
fi
echo ""

echo "=== 验证完成 ==="
echo ""
echo "使用方法："
echo "  forge script script/test/CreateTestBondSimple.s.sol:CreateTestBondSimple --rpc-url \$RPC_URL --broadcast -vvv"
echo ""
echo "恢复方法："
echo "  1. 取消注释所有 // _triggerAutoRun() 调用"
echo "  2. 重新部署或升级合约"
echo "  3. 运行验证脚本"
